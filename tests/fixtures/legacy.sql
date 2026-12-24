BEGIN TRANSACTION;
CREATE TABLE progress(
                    id TEXT PRIMARY KEY, sql TEXT DEFAULT '', note TEXT DEFAULT '',
                    lead TEXT DEFAULT '', completed INTEGER DEFAULT 0
                );
INSERT INTO "progress" VALUES('second-port','SELECT 1;','A previous observation.','orders',1);
CREATE TABLE runs(
                    seq INTEGER PRIMARY KEY, quest TEXT NOT NULL,
                    at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
                    statement TEXT NOT NULL, snapshot TEXT NOT NULL
                );
INSERT INTO "runs" VALUES(1,'second-port','2026-12-24T18:32:10.083Z','EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT 1','{"sql": "SELECT 1;", "session": "A", "action": "explain", "elapsed_ms": 1.5, "columns": ["QUERY PLAN"], "rows": [], "explained": "SELECT 1", "plan": {"Plan": {"Node Type": "Result", "Actual Rows": 1}}}');
CREATE INDEX runs_by_quest ON runs(quest, seq);
COMMIT;
