"""Provision isolated learner identities and PostgreSQL sessions for local lessons."""
import hashlib
import secrets
import threading
import time
from collections import Counter
from contextlib import ExitStack, contextmanager
from datetime import date, datetime, time as clock_time
from decimal import Decimal
from pathlib import Path

import psycopg
from psycopg import sql
from psycopg.pq import TransactionStatus
from pglast import parse_sql
from pglast.stream import RawStream

ROOT = Path(__file__).resolve().parents[1]
PREVIEW = 150
GRADE_LIMIT = 100_000

# PostgreSQL authorization is enforced by the actual login on each learner connection.
# This list limits the lesson interface to SQL forms the runner supports.
ALLOWED = {
    "SelectStmt", "InsertStmt", "UpdateStmt", "DeleteStmt", "MergeStmt",
    "IndexStmt", "CreateStmt", "CreateTableAsStmt", "AlterTableStmt", "DropStmt",
    "TruncateStmt", "ViewStmt", "VacuumStmt", "TransactionStmt", "ExplainStmt",
    "CreateStatsStmt", "VariableShowStmt", "VariableSetStmt", "CreatePolicyStmt",
    "PrepareStmt", "ExecuteStmt", "DeallocateStmt", "RefreshMatViewStmt",
}
SETTINGS = {"work_mem", "enable_seqscan", "enable_indexscan", "enable_bitmapscan",
            "enable_indexonlyscan", "enable_hashjoin", "enable_nestloop", "enable_mergejoin",
            "max_parallel_workers_per_gather", "plan_cache_mode", "transaction_isolation",
            "enable_partition_pruning"}


class LabError(ValueError):
    pass


def inspect_sql(query):
    try:
        stmts = parse_sql(query)
    except Exception as exc:
        raise LabError(str(exc)) from exc
    if len(stmts) != 1:
        raise LabError("Run one SQL statement at a time. Use the same session for transaction steps.")
    node = stmts[0].stmt
    kind = type(node).__name__
    if kind not in ALLOWED:
        raise LabError(f"The course runner does not support {kind.removesuffix('Stmt')}.")
    if kind == "VariableSetStmt" and node.name not in SETTINGS:
        raise LabError("That setting is outside the lesson environment.")
    if kind == "ExplainStmt" and type(node.query).__name__ not in {
        "SelectStmt", "InsertStmt", "UpdateStmt", "DeleteStmt", "MergeStmt", "ExecuteStmt"
    }:
        raise LabError("EXPLAIN a query or prepared statement.")
    explained = RawStream()(node.query) if kind == "ExplainStmt" else None
    return kind, RawStream()(node), explained


def value_for_json(value):
    if isinstance(value, (date, datetime, clock_time)):
        return value.isoformat()
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, (list, tuple)):
        return [value_for_json(v) for v in value]
    if isinstance(value, dict):
        return {k: value_for_json(v) for k, v in value.items()}
    if isinstance(value, float):
        import math
        return value if math.isfinite(value) else str(value)
    if value is None or isinstance(value, (int, str, bool)):
        return value
    return str(value)


def freeze(value):
    """Hash rows with PostgreSQL numeric equality, retaining JSON array order."""
    if isinstance(value, tuple):
        return tuple(freeze(v) for v in value)
    if isinstance(value, list):
        return (list, tuple(freeze(v) for v in value))
    if isinstance(value, dict):
        return (dict, tuple(sorted((k, freeze(v)) for k, v in value.items())))
    if isinstance(value, bool):
        return (bool, value)
    return value


class Slot:
    def __init__(self):
        self.mutex = threading.Lock()
        self.conn = None


class Workspace:
    def __init__(self, prefix):
        self.schema = prefix
        self.role = prefix + "_user"
        self.password = secrets.token_urlsafe(32)
        self.ready = False
        self.gate = threading.Lock()
        self.slots = {s: Slot() for s in ("A", "B")}


class Database:
    def __init__(self, url, ids):
        self.url = url
        self.labs = {
            q: Workspace("ledger_q_" + hashlib.sha256(q.encode()).hexdigest()[:14])
            for q in ids
        }
        self.references = {name: Workspace("ledger_grade_" + name) for name in ("visible", "hidden")}
        with self.admin() as conn:
            dbname = conn.info.dbname
            conn.execute(sql.SQL("REVOKE CREATE, TEMP ON DATABASE {} FROM PUBLIC")
                         .format(sql.Identifier(dbname)))
            conn.execute("REVOKE CREATE ON SCHEMA public FROM PUBLIC")
            conn.execute("CREATE EXTENSION IF NOT EXISTS pg_stat_statements WITH SCHEMA public")
        for name, fixture in self.references.items():
            self.prepare(fixture, readonly=True, extra="hidden" if name == "hidden" else None, reset=True)

    def admin(self):
        return psycopg.connect(self.url, connect_timeout=6, application_name="ledger setup")

    def prepare(self, ws, *, readonly=False, extra=None, reset=False):
        schema, role = sql.Identifier(ws.schema), sql.Identifier(ws.role)
        with self.admin() as conn:
            # Reference datasets are seeded by the administrator before any learner objects exist.
            # Never execute learner-authored SQL through this connection.
            conn.execute("SET LOCAL search_path = pg_catalog")
            exists = conn.execute("SELECT 1 FROM pg_roles WHERE rolname=%s", (ws.role,)).fetchone()
            if not exists:
                conn.execute(sql.SQL("CREATE ROLE {} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT")
                             .format(role))
            if not ws.ready:
                conn.execute(sql.SQL("ALTER ROLE {} PASSWORD {}").format(role, sql.Literal(ws.password)))
            if reset:
                conn.execute(sql.SQL("DROP SCHEMA IF EXISTS {} CASCADE").format(schema))
            exists = conn.execute("SELECT 1 FROM pg_namespace WHERE nspname=%s", (ws.schema,)).fetchone()
            if not exists:
                conn.execute(sql.SQL("CREATE SCHEMA {}").format(schema))
                if not readonly:
                    conn.execute(sql.SQL("GRANT USAGE, CREATE ON SCHEMA {} TO {}").format(schema, role))
                    conn.execute(sql.SQL("GRANT TEMP ON DATABASE {} TO {}").format(
                        sql.Identifier(conn.info.dbname), role))
                    conn.execute(sql.SQL("SET LOCAL ROLE {}").format(role))
                conn.execute(sql.SQL("SET LOCAL search_path TO {}, public").format(schema))
                for source in ["seed"] + ([extra] if extra else []):
                    conn.execute((ROOT / "db" / f"{source}.sql").read_text())
                if readonly:
                    conn.execute(sql.SQL("GRANT USAGE ON SCHEMA {} TO {}").format(schema, role))
                    conn.execute(sql.SQL("GRANT SELECT ON ALL TABLES IN SCHEMA {} TO {}").format(schema, role))
        ws.ready = True

    def connect(self, ws, session, readonly=False):
        options = (f"-c search_path={ws.schema},public -c timezone=UTC -c statement_timeout=8000 "
                   "-c lock_timeout=2500 -c idle_in_transaction_session_timeout=900000 "
                   "-c work_mem=4MB")
        if readonly:
            options += " -c default_transaction_read_only=on"
        return psycopg.connect(self.url, user=ws.role, password=ws.password, options=options,
                               application_name=f"Ledger {session}", connect_timeout=5, autocommit=True)

    @contextmanager
    def session(self, quest, label):
        ws = self.labs[quest]
        slot = ws.slots[label]
        with ws.gate:
            if not ws.ready:
                self.prepare(ws)
            slot.mutex.acquire()
        try:
            if not slot.conn or slot.conn.closed:
                slot.conn = self.connect(ws, label)
            yield slot.conn
        finally:
            slot.mutex.release()

    def cancel(self, quest, label):
        conn = self.labs[quest].slots[label].conn
        if conn and not conn.closed:
            conn.cancel()
        return {"ok": True}

    def reset(self, quest, scale):
        ws = self.labs[quest]
        with ws.gate, ExitStack() as locks:
            for slot in ws.slots.values():
                locks.enter_context(slot.mutex)
                if slot.conn:
                    slot.conn.close()
                    slot.conn = None
            self.prepare(ws, extra="scale" if scale == "large" else None, reset=True)
        return {"ok": True, "scale": scale}

    def schema(self, quest):
        ws = self.labs[quest]
        with ws.gate:
            if not ws.ready:
                self.prepare(ws)
            # A separate, unprivileged connection keeps the explorer usable during an open transaction.
            with self.connect(ws, "schema") as conn:
                rows = conn.execute("""
                    SELECT c.relname, a.attname, format_type(a.atttypid, a.atttypmod)
                    FROM pg_catalog.pg_attribute a JOIN pg_catalog.pg_class c ON c.oid = a.attrelid
                    WHERE c.relnamespace = current_schema()::regnamespace
                      AND c.relkind IN ('r','p','v','m') AND a.attnum > 0 AND NOT a.attisdropped
                    ORDER BY c.relname, a.attnum
                """).fetchall()
        tables = {}
        for table, name, typ in rows:
            tables.setdefault(table, []).append({"name": name, "type": typ})
        return [{"name": table, "columns": cols} for table, cols in tables.items()]

    def execute(self, quest, label, query, action, kind):
        if action == "explain":
            if kind != "SelectStmt":
                raise LabError("The plan button accepts SELECT queries. Enter explicit EXPLAIN for other statements.")
            query = "EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) " + query
            kind = "ExplainStmt"
        with self.session(quest, label) as conn:
            start = time.monotonic()
            if kind == "SelectStmt":
                # A server-side cursor bounds memory even when an exploratory SELECT returns millions of rows.
                with conn.transaction(), conn.cursor(name="ledger_preview") as cur:
                    cur.execute(query)
                    rows = cur.fetchmany(PREVIEW + 1)
                    columns = [col.name for col in cur.description or ()]
                    status = "SELECT"
            else:
                with conn.cursor() as cur:
                    cur.execute(query)
                    columns = [col.name for col in cur.description or ()]
                    rows = cur.fetchmany(PREVIEW + 1) if columns else []
                    status = cur.statusmessage or "OK"
            elapsed = round((time.monotonic() - start) * 1000, 2)
            in_transaction = conn.info.transaction_status == TransactionStatus.INTRANS
        result = {"columns": columns, "rows": value_for_json(rows[:PREVIEW]),
                  "truncated": len(rows) > PREVIEW, "elapsed_ms": elapsed,
                  "feedback": status, "in_transaction": in_transaction}
        if kind == "ExplainStmt" and rows and isinstance(rows[0][0], list):
            result["plan"] = rows[0][0][0]
        return result

    def grade_result(self, quest, query):
        for fixture_name, ws in self.references.items():
            with self.connect(ws, "assessment", readonly=True) as conn, conn.transaction():
                def read(statement):
                    with conn.cursor(name="ledger_assessment") as cur:
                        cur.execute(statement)
                        rows = cur.fetchmany(GRADE_LIMIT + 1)
                        if len(rows) > GRADE_LIMIT:
                            raise LabError("The submitted result exceeds the assessment row limit.")
                        return [column.name for column in cur.description or ()], [freeze(r) for r in rows]

                expected_names, expected = read(quest["solution"])
                names, actual = read(query)
            if names != expected_names:
                return False, f"Expected columns {', '.join(expected_names)}. Received {', '.join(names)}."
            want, got = Counter(expected), Counter(actual)
            if want != got:
                missing, extra = list((want - got).items()), list((got - want).items())
                detail = []
                if missing:
                    detail.append(f"Missing row {missing[0][0]!r} ({missing[0][1]} occurrence(s)).")
                if extra:
                    detail.append(f"Unexpected row {extra[0][0]!r} ({extra[0][1]} occurrence(s)).")
                return False, (f"{fixture_name.title()} fixture expected {len(expected)} rows and received "
                               f"{len(actual)}. " + " ".join(detail))[:1400]
            if quest.get("ordered") and actual != expected:
                return False, f"Rows match on the {fixture_name} fixture. Check the requested sort order and tie-breaker."
        return True, "Signed off. Values, duplicate counts and requested ordering match on both fixtures."
