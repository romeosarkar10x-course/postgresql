"""Exercise the HTTP entry points in a fresh Compose project with a real database."""
import json
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from investigations import verify

ROOT = Path(__file__).resolve().parents[1]
ORIGIN = "http://127.0.0.1:8000"


def api(route, body=None):
    data = None if body is None else json.dumps(body).encode()
    request = Request(ORIGIN + route, data=data, headers={"Content-Type": "application/json"})
    try:
        with urlopen(request, timeout=30) as response:
            return json.load(response)
    except HTTPError as error:
        raise AssertionError(f"{route} returned {error.code}: {error.read().decode()}") from error


def start():
    process = subprocess.Popen([sys.executable, "-m", "server.app"], cwd=ROOT)
    for _ in range(120):
        if process.poll() is not None:
            raise RuntimeError(f"Server exited with {process.returncode}")
        try:
            api("/api/quests")
            return process
        except URLError:
            time.sleep(0.25)
    process.terminate()
    process.wait()
    raise RuntimeError("Course server did not start")


def exercise():
    quests = api("/api/quests")
    assert len({q["id"] for q in quests}) == len(quests) >= 28
    first = next(q for q in quests if q["mode"] == "result")
    quest_id = first["id"]

    def run(sql, action="run", session="A"):
        return api("/api/run", dict(id=quest_id, sql=sql, action=action, session=session))

    with urlopen(ORIGIN + "/") as response:
        assert b"The Night" in response.read()
    assert "orders" in {table["name"] for table in api("/api/schema?id=" + quest_id)}
    counts = run("""SELECT count(*) AS joined_rows, count(DISTINCT o.id) AS orders
                     FROM orders o JOIN payments p ON o.id = p.order_id WHERE o.status = 'paid'""")
    assert counts["rows"] == [[127, 100]], counts
    assert run("SELECT id FROM orders LIMIT 1", "explain")["plan"]
    assert run("SELECT 42 AS wrong", "submit")["passed"] is False
    api("/api/progress", dict(id=quest_id, sql=first["solution"], note="casebook persistence"))
    for quest in quests:
        if quest["mode"] == "result":
            payload = dict(id=quest["id"], sql=quest["solution"], session="A")
            if quest.get("requiresPlan"):
                tradeoff = "A payment lookup index can reduce read work while adding an index entry per insert."
                assert not api("/api/run", dict(payload, action="submit", note=tradeoff))["passed"]
                api("/api/run", dict(payload, action="explain"))
                assert not api("/api/run", dict(payload, action="submit", note=""))["passed"]
                payload["note"] = tradeoff
            result = api("/api/run", dict(payload, action="submit"))
            assert result.get("passed"), (quest["id"], result)
    run("BEGIN ISOLATION LEVEL REPEATABLE READ")
    assert run("SELECT count(*) FROM orders")["rows"] == [[101]]
    run("""INSERT INTO orders (id, merchant_id, status, placed_at, total)
           VALUES (5050, 1, 'pending', now(), 0)""", session="B")
    assert run("SELECT count(*) FROM orders")["rows"] == [[101]]
    run("COMMIT")
    assert run("SELECT count(*) FROM orders")["rows"] == [[102]]
    api("/api/reset", dict(id=quest_id, scale="large"))
    assert run("SELECT count(*) FROM orders")["rows"] == [[60101]]
    api("/api/reset", dict(id=quest_id, scale="small"))
    assert run("SELECT count(*) FROM orders")["rows"] == [[101]]
    assert api("/api/progress")[quest_id]["completed"]
    api("/api/progress", dict(id=quest_id, sql="SELECT 1", note="casebook persistence"))
    return quest_id


if __name__ == "__main__":
    server = start()
    try:
        quest_id = exercise()
        verify()
    finally:
        server.terminate()
        server.wait()
    server = start()
    try:
        saved = api("/api/progress")[quest_id]
        assert saved["completed"] and saved["sql"] == "SELECT 1" and saved["note"] == "casebook persistence"
        print("Passed reference submissions, fixture counts, plan, A/B visibility, reset and restart.")
    finally:
        server.terminate()
        server.wait()
