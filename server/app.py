"""HTTP entry point for a single learner's local Night Market workshop."""
import json
import os
import re
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

import psycopg

from .database import Database, LabError, ROOT, inspect_sql
from .state import Casebook


class Workshop:
    def __init__(self, url, state_dir):
        quests = json.loads((ROOT / "content" / "quests.json").read_text())
        self.quests = {quest["id"]: quest for quest in quests}
        self.db = Database(url, self.quests)
        self.book = Casebook(state_dir)

    def get(self, path, params):
        if path == "/api/quests":
            return list(self.quests.values())
        if path == "/api/progress":
            return self.book.progress()
        if path == "/api/health":
            return {"ok": True}
        quest = params.get("id", [next(iter(self.quests))])[0]
        if quest not in self.quests:
            raise LabError("Unknown quest.")
        if path == "/api/schema":
            return self.db.schema(quest)
        if path == "/api/history":
            return self.book.history(quest)
        raise FileNotFoundError(path)

    def post(self, path, body):
        quest_id = body.get("id")
        if not isinstance(quest_id, str) or quest_id not in self.quests:
            raise LabError("Choose a quest before using the laboratory.")
        for field, limit in (("sql", 40000), ("note", 20000), ("lead", 200)):
            if field in body and (not isinstance(body[field], str) or len(body[field]) > limit):
                raise LabError(f"{field.title()} must be text of at most {limit} characters.")
        session = body.get("session", "A")
        if session not in ("A", "B"):
            raise LabError("Choose session A or B.")
        if path == "/api/reset":
            scale = body.get("scale", "small")
            if scale not in ("small", "large"):
                raise LabError("Choose the small or large fixture.")
            return self.db.reset(quest_id, scale)
        if path == "/api/cancel":
            return self.db.cancel(quest_id, session)
        if path == "/api/progress":
            self.book.save(quest_id, body)
            return {"ok": True}
        if path != "/api/run":
            raise FileNotFoundError(path)
        action = body.get("action", "run")
        if action not in ("run", "explain", "submit"):
            raise LabError("Unknown query action.")
        quest = self.quests[quest_id]
        query = body.get("sql", "").strip()
        kind, canonical, explained = inspect_sql(query)
        if action == "submit" and quest["mode"] == "result" and kind != "SelectStmt":
            raise LabError("Submit one SELECT statement that returns the requested result.")
        observed = "EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) " + canonical if action == "explain" else canonical
        try:
            result = self.db.execute(quest_id, session, query, action, kind)
        except psycopg.Error as exc:
            # A lock conflict or a serializable abort is an observable result in concurrency labs.
            if exc.sqlstate in {"55P03", "40001"}:
                self.book.record(quest_id, observed, {"sql": query, "session": session,
                    "action": action, "error": exc.sqlstate, "elapsed_ms": 0,
                    "columns": ["SQLSTATE"], "rows": [[exc.sqlstate]]})
            raise
        # Keep small samples and the actual plan so runs remain comparable after a reset.
        sample = result["rows"][:4] if "plan" not in result else []
        if len(json.dumps(sample, ensure_ascii=False)) > 16000:
            sample = [["(large value omitted from casebook)"]]
        self.book.record(quest_id, observed, {
            "sql": query, "session": session, "action": action,
            "elapsed_ms": result["elapsed_ms"], "columns": result["columns"], "rows": sample,
            "explained": canonical if action == "explain" else explained,
            **({"plan": result["plan"]} if "plan" in result else {})
        })
        if action == "submit":
            if quest["mode"] == "result":
                passed, feedback = self.db.grade_result(quest, query)
                if passed and quest.get("requiresPlan"):
                    planned = any(r["explained"] == canonical and not r["error"]
                                  for r in self.book.evidence(quest_id))
                    if not planned:
                        passed, feedback = False, "The result is correct. Capture a plan for this version of your SQL before signing it."
                    elif len(body.get("note", "").strip()) < 20:
                        passed, feedback = False, "The result and plan are ready. Record the write trade-off in your casebook."
            else:
                passed, feedback = self.grade_investigation(quest, body.get("note", ""))
            result.update(passed=passed, feedback=feedback)
            self.book.save(quest_id, body, completed=passed)
        return result

    def grade_investigation(self, quest, note):
        observations = self.book.evidence(quest["id"])
        statements = [o["statement"] for o in observations if not o["error"]]
        checks = quest.get("evidence", [])
        if not checks:
            return False, "This investigation needs an evidence rubric before it can be assessed."
        for i, pattern in enumerate(checks):
            if not any(re.search(pattern, s, re.I | re.S) for s in statements):
                labels = quest.get("evidenceLabels", [])
                next_step = labels[i] if i < len(labels) else f"Complete experiment step {i + 1} in the field guide."
                return False, f"Evidence checkpoint {i + 1} of {len(checks)} is still open. {next_step}"
        timeline = iter(observations)
        for step in quest.get("evidenceSequence", []):
            if not any((not step.get("session") or row["session"] == step["session"])
                       and row["error"] == step.get("error")
                       and re.search(step["pattern"], row["statement"], re.I | re.S)
                       for row in timeline):
                return False, "The casebook is missing a step in the experiment. " + step["label"]
        if len(note.strip()) < 20:
            return False, "Add a casebook explanation of at least 20 characters. Include your observation and its cause."
        return True, "Recorded the required experiment steps and your explanation. Compare your reasoning with the worked review."


class Handler(SimpleHTTPRequestHandler):
    server_version = "Ledger"
    sys_version = ""

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT / "dist"), **kwargs)

    def json_response(self, status, data):
        encoded = json.dumps(data, ensure_ascii=False, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(encoded)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(encoded)

    def dispatch(self, is_post=False):
        parts = urlsplit(self.path)
        try:
            if is_post:
                origin = self.headers.get("Origin")
                if origin and urlsplit(origin).netloc != self.headers.get("Host"):
                    return self.json_response(403, {"error": "Cross-origin requests are disabled."})
                if self.headers.get_content_type() != "application/json":
                    return self.json_response(415, {"error": "Send an application/json request."})
                size = int(self.headers.get("Content-Length", "0"))
                if not 0 < size <= 300000:
                    return self.json_response(413, {"error": "Request body size exceeds the lab limit or is empty."})
                body = json.loads(self.rfile.read(size))
                if not isinstance(body, dict):
                    raise LabError("Expected a JSON object.")
                data = self.server.workshop.post(parts.path, body)
            else:
                data = self.server.workshop.get(parts.path, parse_qs(parts.query))
            self.json_response(200, data)
        except FileNotFoundError as exc:
            if isinstance(exc.filename, str):
                self.log_error("Missing application resource: %s", exc.filename)
                return self.json_response(500, {"error": "The course installation is missing a required resource."})
            self.json_response(404, {"error": "Unknown API route."})
        except (LabError, ValueError, UnicodeError) as exc:
            self.json_response(400, {"error": str(exc)})
        except psycopg.Error as exc:
            message = exc.diag.message_primary or "The lab connection is unavailable. Retry the request."
            if exc.sqlstate == "25P02":
                message += " Run ROLLBACK in this session."
            self.json_response(400 if exc.sqlstate else 503, {"error": message, "code": exc.sqlstate})
        except (BrokenPipeError, ConnectionResetError):
            return
        except Exception as exc:
            self.log_error("Unhandled %s: %s", type(exc).__name__, exc)
            self.json_response(500, {"error": "Unexpected server error. Check the app logs."})

    def do_GET(self):
        if urlsplit(self.path).path.startswith("/api/"):
            self.dispatch()
        else:
            super().do_GET()

    def do_POST(self):
        self.dispatch(is_post=True)

    def list_directory(self, path):
        self.send_error(HTTPStatus.NOT_FOUND)


def main():
    workshop = Workshop(os.environ["DATABASE_URL"], os.getenv("STATE_DIR", "/tmp/ledger-state"))
    host, port = os.getenv("HOST", "127.0.0.1"), int(os.getenv("PORT", "8000"))
    server = ThreadingHTTPServer((host, port), Handler)
    server.workshop = workshop
    print(f"Night Market Ledger listening on {host}:{port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
