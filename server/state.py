"""Local casebook, independent of all resettable PostgreSQL fixtures."""
import json
import sqlite3
from contextlib import contextmanager
from pathlib import Path


class Casebook:
    def __init__(self, directory):
        Path(directory).mkdir(parents=True, exist_ok=True)
        self.path = Path(directory) / "casebook.sqlite3"
        with self.connection() as db:
            db.executescript("""
                PRAGMA journal_mode=WAL;
                CREATE TABLE IF NOT EXISTS progress(
                    id TEXT PRIMARY KEY, sql TEXT DEFAULT '', note TEXT DEFAULT '',
                    lead TEXT DEFAULT '', completed INTEGER DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS runs(
                    seq INTEGER PRIMARY KEY, quest TEXT NOT NULL,
                    at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
                    statement TEXT NOT NULL, snapshot TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS runs_by_quest ON runs(quest, seq);
            """)

    @contextmanager
    def connection(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.row_factory = sqlite3.Row
        try:
            with db:
                yield db
        finally:
            db.close()

    def save(self, quest, fields, completed=False):
        with self.connection() as db:
            db.execute("INSERT OR IGNORE INTO progress(id) VALUES (?)", (quest,))
            for key in ("sql", "note", "lead"):
                if key in fields:
                    db.execute(f"UPDATE progress SET {key} = ? WHERE id = ?", (fields[key], quest))
            if completed:
                db.execute("UPDATE progress SET completed = 1 WHERE id = ?", (quest,))

    def progress(self):
        with self.connection() as db:
            return {r["id"]: {**dict(r), "completed": bool(r["completed"])}
                    for r in db.execute("SELECT * FROM progress")}

    def record(self, quest, canonical, snapshot):
        with self.connection() as db:
            db.execute("INSERT INTO runs(quest,statement,snapshot) VALUES (?,?,?)",
                       (quest, canonical, json.dumps(snapshot, ensure_ascii=False)))
            # Keep the notebook bounded; a full campaign can include many exploratory queries.
            db.execute("""DELETE FROM runs WHERE quest=? AND seq < (
                              SELECT seq FROM runs WHERE quest=? ORDER BY seq DESC LIMIT 1 OFFSET 199
                          )""", (quest, quest))

    def history(self, quest):
        with self.connection() as db:
            return [{**json.loads(r["snapshot"]), "at": r["at"]} for r in db.execute(
                "SELECT at,snapshot FROM runs WHERE quest=? ORDER BY seq DESC", (quest,))]

    def evidence(self, quest):
        with self.connection() as db:
            return [dict(r) for r in db.execute("""
                SELECT statement, json_extract(snapshot, '$.session') AS session,
                       json_extract(snapshot, '$.error') AS error,
                       json_extract(snapshot, '$.explained') AS explained
                FROM runs WHERE quest=? ORDER BY seq
            """, (quest,))]
