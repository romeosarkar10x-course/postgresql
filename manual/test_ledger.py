"""Offline coverage checks. All positive evidence in tests lives in a temporary directory."""

from hashlib import sha256
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import ledger


class ReleaseTest(unittest.TestCase):
    def test_published_report(self):
        snapshots, rows, exclusions = ledger.load()
        published = (ledger.ROOT / "manual/coverage.txt").read_text(encoding="utf-8")
        self.assertEqual(ledger.report(snapshots, rows, exclusions), published)
        self.assertEqual(len(rows), 18765 + 19088)
        self.assertEqual(sum(row["scope"] == "core" for row in rows), 14711 + 14975)
        courses = ledger.course(ledger.ROOT)
        self.assertEqual(len(courses), 623)
        for version in ("17.12", "18.7"):
            self.assertEqual(ledger.mapped_courses(rows, version), courses.keys())
            for row in rows:
                if "/extension/" in row["id"]:
                    self.assertEqual((row["scope"], row["area"], row["section"]), ("core", "appendixes", "12"))
                if row["version"] == version and row["existing"]:
                    self.assertIn(row["exercise"], row["existing"].split())
                    self.assertNotEqual(row["prerequisites"], "unassessed")
        for damaged in (rows[1:], [rows[1], *rows[1:]]):
            with self.assertRaisesRegex(ValueError, "missing or duplicate"):
                ledger.report(snapshots, damaged, exclusions)

    def test_release_gaps(self):
        snapshots, rows, exclusions = ledger.load()
        for version in snapshots:
            core = [r for r in rows if r["version"] == version and r["scope"] == "core"]
            pending = list(ledger.gaps(rows, version))
            self.assertEqual(pending, [r for r in core if r["status"] != "passed"])
            self.assertTrue({"sspi-auth", "auth-bsd"} <= {r["id"] for r in pending})
        # Simulate a review change with identical totals to catch stale gap descriptions.
        row = next(r for r in rows if r["id"] == "auth-bsd" and r["version"] == "18.7")
        row["missing_skill"] = "Recheck helper failure"
        first, second = ledger.report(snapshots, rows, exclusions).split("18.7  inventory SHA-256")
        self.assertNotIn(row["missing_skill"], first)
        self.assertIn(row["missing_skill"], second)
        self.assertIn("module/pg_overexplain", first)
        self.assertNotIn("module/pg_overexplain", second)

    def test_published_retest_count(self):
        snapshots, rows, _ = ledger.load()
        before, after = "17.12", "18.7"
        by_id = [{row["id"]: row for row in rows if row["version"] == version} for version in (before, after)]
        changes = ledger.changes(snapshots[before], snapshots[after], *by_id)
        count = sum(change["action"] == "retest" for change in changes)
        guide = (ledger.ROOT / "manual/LEDGER.md").read_text(encoding="utf-8")
        self.assertIn(f" {count} unchanged mapped rows to retest", " ".join(guide.split()))

    def test_index_methods(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            methods = {key for key, row in entries.items() if row["parent"] == "indexes-types"}
            self.assertEqual(len(methods), 6)
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "4"
                      and "indexes" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, methods | {"indexes-opclass", "indexes-multicolumn", "indexes-ordering",
                                               "indexes-unique", "indexes-expressional", "indexes-partial",
                                               "indexes-index-only-scans"}, version)

    def test_multilingual_search(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            controls = {key for key, row in entries.items() if row["parent"] == "textsearch-controls"}
            self.assertEqual(len(controls), 4)
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "4"
                      and "search" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, controls | {"textsearch-configuration-testing", "textsearch-indexes",
                                                "textsearch-parsers", "textsearch-snowball-dictionary",
                                                "textsearch-stopwords", "textsearch-tables-index",
                                                "pgtrgm-funcs-ops", "pgtrgm-index"}, version)

    def test_isolation_schedules(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "5"
                      and "isolation" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"transaction-iso", "xact-read-committed", "xact-repeatable-read",
                                      "xact-serializable", "mvcc-serialization-failure-handling"}, version)

    def test_bundled(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        guide = (ledger.ROOT / "fieldwork/bundled.md").read_text(encoding="utf-8")
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            headings = {key for key, row in entries.items() if row["kind"] in ("sect1", "sect2", "program")
                        and row["parent"] in
                        ("contrib", "contrib-spi", "contrib-prog-client", "contrib-prog-server")}
            objects = {key for key, row in entries.items() if row["parent"] in headings
                       and row["kind"] in ("module", "program")}
            self.assertEqual({entries[key]["parent"] for key in objects}, headings)
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "12"
                      and "bundled" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, headings | objects | {"external-extensions"})
            for key in objects:
                self.assertIn("`" + entries[key]["title"] + "`", guide)

    def test_upstream(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "13"
                      and "upstream" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"bug-reporting-what-to-report", "sourcerepo", "source-format",
                                      "regress-run-existing-inst", "regress-additional", "regress-tap",
                                      "nls-mechanics", "docguide-build-html", "acronyms", "glossary", "color-when"})

    def test_internals(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "internals" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"system-catalog-declarations", "system-catalog-initial-data",
                                      "bki-format", "row-estimation-examples", "backup-manifest-toplevel",
                                      "backup-manifest-files", "backup-manifest-wal-ranges"})

    def test_callbacks(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "callbacks" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"fdw-callbacks-scan", "tablesample-support-functions",
                                      "custom-scan-execution-callbacks", "tableam", "index-functions",
                                      "custom-rmgr"}, version)

    def test_modules(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "modules" in r["existing"].split() and r["status"] in ("guided", "passed")}
            expected = {"plhandler", "bgworker", "logicaldecoding-output-plugin-callbacks",
                        "archive-module-archive", "archive-module-shutdown"}
            if version == "18.7":
                expected.add("oauth-validator-callback-validate")
            self.assertEqual(mapped, expected, version)

    def test_pgxs(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "pgxs" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"extend-pgxs", "extend-extensions-files", "extend-extensions-updates",
                                      "xfunc-c", "xfunc-optimization", "xtypes", "xoper", "xaggr",
                                      "spi-memory", "sql-createcast"}, version)

    def test_series(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "series" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"external-extensions", "functions-srf",
                                      "ddl-partitioning-declarative-maintenance"}, version)

    def test_fdw(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "12"
                      and "fdw" in r["existing"].split() and r["exercise"] == "fdw"
                      and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"postgres-fdw-options-connection", "postgres-fdw-transaction-management",
                                      "postgres-fdw-remote-query-optimization"}, version)

    def test_spatial(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "12"
                      and "spatial" in r["existing"].split() and r["exercise"] == "spatial"
                      and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"external-extensions"}, version)

    def test_managed(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "managed" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"app-pgdump", "app-pgrestore", "monitoring-pg-stat-activity-view"}, version)

    def test_patch(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "patch" in r["existing"].split() and r["status"] in ("guided", "passed")}
            expected = {"upgrading", "ddl-generated-columns", "view-pg-backend-memory-contexts",
                        "release-" + version.replace(".", "-") + "-migration"}
            if version == "18.7":
                expected.add("release-18-migration")
            self.assertEqual(mapped, expected, version)

    def test_cutover(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "11"
                      and "cutover" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"upgrading", "upgrading-via-pg-upgrade", "upgrading-via-replication"}, version)

    def test_patroni(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "10"
                      and "patroni" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"warm-standby-failover"}, version)

    def test_fence(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "fence" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"warm-standby-failover", "backup-timelines",
                                      "app-pgrewind", "app-pgrewind/notes"}, version)

    def test_cdc(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "10"
                      and "cdc" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"logicaldecoding-sql", "replication-origins",
                                      "logical-replication-row-filter-initial-data-sync",
                                      "logical-replication-row-filter-partitioned-table",
                                      "logical-replication-row-filter-restrictions",
                                      "logical-replication-col-lists", "logical-replication-conflicts"}, version)

    def test_slots(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "10"
                      and "slots" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"streaming-replication-slots", "logicaldecoding-replication-slots",
                                      "view-pg-replication-slots"}, version)

    def test_quorum(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "10"
                      and "quorum" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"streaming-replication-monitoring", "cascading-replication",
                                      "synchronous-replication-multiple-standbys", "synchronous-replication-performance",
                                      "hot-standby-conflict"}, version)

    def test_integrity(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "9"
                      and "integrity" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"checksums", "amcheck-repairing-corruption", "app-pgamcheck",
                                      "app-pgchecksums"}, version)

    def test_pitr(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "9"
                      and "pitr" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"runtime-config-wal-recovery-target", "backup-pitr-recovery"}, version)

    def test_incremental(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "9"
                      and "incremental" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"backup-incremental-backup", "runtime-config-wal-summarization",
                                      "app-pgbasebackup", "app-pgcombinebackup", "app-pgverifybackup"}, version)

    def test_backups(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and "backups" in r["existing"].split()
                      and r["status"] in ("guided", "passed")}
            expected = {"backup-dump-all", "backup-archiving-wal", "app-pgbasebackup", "app-pgverifybackup",
                        "backup-pitr-recovery"}
            self.assertEqual(mapped, expected, version)

    def test_quota(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "quota" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"disk-usage", "disk-full", "manage-ag-tablespaces", "logfile-maintenance",
                                      "setting/log_parameter_max_length"}, version)

    def test_maintenance(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "9"
                      and "maintenance" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"autovacuum", "vacuum-for-space-recovery", "vacuum-for-wraparound",
                                      "vacuum-for-multixact-wraparound", "routine-reindex"}, version)

    def test_rollout(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "rollout" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"sql-altertable", "sql-createindex-concurrently", "sql-for-update-share",
                                      "xact-read-committed"}, version)

    def test_stream(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "stream" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"sql-copy", "xact-repeatable-read", "monitoring-pg-stat-activity-view",
                                      "streaming-replication-monitoring"}, version)

    def test_outbox(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "outbox" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"sql-insert", "sql-commit", "sql-rollback", "sql-for-update-share"}, version)

    def test_replay(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "replay" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"sql-insert", "sql-commit", "sql-rollback",
                                      "mvcc-serialization-failure-handling"}, version)

    def test_pooling(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "pooling" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"sql-set", "sql-discard", "sql-prepare", "sql-createtable",
                                      "advisory-locks", "protocol-flow-ext-query"}, version)

    def test_service(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "service" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"datatype-numeric-decimal", "datatype-datetime", "setting/statement_timeout",
                                      "setting/max_connections", "setting/superuser_reserved_connections"}, version)

    def test_libpq(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        expected = set("""
            protocol-flow-start-up protocol-flow-simple-query protocol-flow-ext-query protocol-flow-pipelining
            protocol-flow-canceling-requests protocol-copy libpq-exec-main libpq-async libpq-cancel-functions
            libpq-pipeline-sending libpq-pipeline-results libpq-pipeline-errors libpq-copy-send libpq-copy-receive
            ecpg-declare-sections ecpg-retrieving lo-create lo-open lo-write lo-read lo-close lo-unlink
        """.split())
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "8"
                      and "libpq" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, expected, version)

    def test_budget(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "7"
                      and "budget" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"setting/shared_buffers", "setting/maintenance_work_mem", "setting/work_mem",
                                      "setting/hash_mem_multiplier", "pgstattuple-funcs",
                                      "monitoring-pg-stat-database-view"}, version)

    def test_planner(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "7"
                      and "planner" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"planner-stats-single-column", "planner-stats-extended-mcv-lists",
                                      "setting/work_mem", "setting/plan_cache_mode", "ddl-partition-pruning",
                                      "using-explain-analyze", "how-parallel-query-works", "jit-decision",
                                      "setting/geqo_threshold"}, version)

    def test_diagnose(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "7"
                      and "diagnose" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"monitoring-pg-stat-io-view", "pgstatstatements-pg-stat-statements",
                                      "auto-explain-configuration-parameters"}, version)

    def test_load(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "7"
                      and "load" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"pgbench-run-options", "pgbench/notes/custom-scripts",
                                      "pgbench/notes/per-transaction-logging", "failures-and-retries"}, version)

    def test_wal(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "6"
                      and "wal" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"pgbuffercache-pg-buffercache", "pgbuffercache-pg-buffercache-evict",
                                      "wal-intro", "wal-configuration", "pgwaldump", "pgwalinspect-funcs"}, version)

    def test_btree(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "6"
                      and "btree" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"btree-structure", "btree-deduplication", "pageinspect-b-tree-funcs",
                                      "amcheck-functions"}, version)

    def test_heap(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "6"
                      and "heap" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"storage-hot", "storage-vm", "storage-page-layout", "ddl-system-columns",
                                      "pageinspect-general-funcs", "pageinspect-heap-funcs", "pgvisibility-funcs"}, version)

    def test_storage(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "6"
                      and "storage" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"manage-ag-tablespaces", "storage-file-layout", "storage-fsm",
                                      "storage-vm", "storage-init", "storage-toast", "storage-toast-ondisk"}, version)

    def test_processes(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "6"
                      and "processes" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"query-path", "connect-estab", "parser-stage", "rule-system",
                                      "planner-optimizer", "monitoring-ps", "monitoring-pg-stat-activity-view",
                                      "vacuum-progress-reporting"}, version)

    def test_languages(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "5"
                      and "languages" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"plpgsql-statements-returning-return", "plpgsql-errors-and-messages",
                                      "pltcl-functions", "pltcl-data", "plperl-funcs", "plperl-trusted",
                                      "plpython-funcs", "plpython-data-type-mapping", "plpython-data-null"}, version)

    def test_dispatch_alerts(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "triggers" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"rules-update-how", "rules-triggers", "trigger-definition",
                                      "event-trigger-definition", "plpgsql-event-trigger", "plpgsql-dml-trigger",
                                      "sql-createtrigger", "sql-createrule", "sql-createeventtrigger", "sql-listen",
                                      "sql-notify"}, version)

    def test_batch_routines(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "routines" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"parallel-labeling", "plpgsql-cursor-opening-open-for-execute",
                                      "plpgsql-cursor-using-fetch", "plpgsql-declaration-records",
                                      "sql-createfunction-security", "plpgsql-statements-executing-dyn",
                                      "plpgsql-transactions", "xfunc-volatility", "plpgsql-statements-diagnostics",
                                      "plpgsql-error-trapping", "plpgsql-exception-diagnostics", "sql-call",
                                      "sql-do", "xfunc-sql-base-functions"}, version)

    def test_dispatch_locks(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "5"
                      and "locks" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"advisory-locks", "locking-deadlocks", "locking-rows", "locking-tables",
                                      "setting/lock_timeout", "setting/statement_timeout", "setting/deadlock_timeout",
                                      "sql-rollback-to", "two-phase", "view-pg-locks", "view-pg-prepared-xacts"}, version)

    def test_json_shipments(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "json" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"json-keys-elements", "json-doc-design", "json-containment",
                                      "json-indexing", "functions-json-processing", "functions-sqljson-path",
                                      "functions-sqljson-table"}, version)

    def test_portability_appendices(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "3"
                      and "portability" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"errcodes-appendix", "datetime-input-rules", "sql-keywords-appendix",
                                      "features-sql-standard", "limits"}, version)

    def test_schema_reconstruction(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "schema" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(mapped, {"infoschema-tables", "infoschema-columns", "infoschema-table-constraints",
                                      "catalog-pg-namespace", "catalog-pg-class", "catalog-pg-attribute",
                                      "catalog-pg-attrdef", "catalog-pg-constraint"}, version)

    def test_locale_cases(self):
        fixtures = {p.stem for p in (ledger.ROOT / "fieldwork/locale").glob("*.case")}
        guide = (ledger.ROOT / "fieldwork/locale.md").read_text(encoding="utf-8")
        self.assertEqual(fixtures, {"functions-string", "multibyte-automatic-conversion", "catalog-pg-collation",
                                    "collation-nondeterministic", "indexes-collations", "datatype-timezones",
                                    "functions-datetime-zoneconvert", "datetime-invalid-input"})
        for topic in fixtures:
            self.assertIn(f"](locale/{topic}.case)", guide)
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "3"
                      and "locale" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(fixtures, mapped, version)

    def test_function_boundaries(self):
        fixtures = {p.stem: p for p in (ledger.ROOT / "fieldwork/functions").glob("*.case")}
        guide = (ledger.ROOT / "fieldwork/functions.md").read_text(encoding="utf-8")
        for topic, path in fixtures.items():
            self.assertIn(f"](functions/{topic}.case)", guide)
            lines = path.read_text(encoding="utf-8").splitlines()
            for prefix in ("probe null ", "probe empty ", "probe boundary ", "reject "):
                self.assertTrue(any(line.startswith(prefix) for line in lines), (topic, prefix))
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            required = {key for key, entry in entries.items() if entry["parent"] == "functions"
                        and entry["kind"] == "sect1"}
            self.assertTrue(required, version)
            resolution = {"typeconv-oper", "typeconv-func", "typeconv-query", "typeconv-union-case",
                          "extend-types-polymorphic"}
            self.assertEqual(required, {key for key in fixtures if key.startswith("functions-")}, version)
            self.assertEqual(resolution, fixtures.keys() - required, version)
            self.assertTrue(resolution <= entries.keys(), version)
            mapped = {r["id"] for r in reviews if r["version"] == version and r["section"] == "3"
                      and "functions" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(required | resolution, mapped, version)

    def test_type_boundaries(self):
        fixtures = {p.stem for p in (ledger.ROOT / "fieldwork/types").glob("*.case")}
        guide = (ledger.ROOT / "fieldwork/types.md").read_text(encoding="utf-8")
        for topic in fixtures:
            self.assertIn(f"](types/{topic}.case)", guide)
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            # Numeric families have individual cases under the chapter's numeric overview.
            families = {key for key, entry in entries.items()
                        if entry["parent"] in ("datatype", "datatype-numeric") and entry["kind"] in ("sect1", "sect2")}
            required = (families - {"datatype-numeric"}) | {
                "datatype-interval-input", "datatype-jsonpath", "functions-info-snapshot"}
            self.assertTrue(required <= fixtures, (version, required - fixtures))
            mapped = {r["id"] for r in reviews if r["version"] == version
                      and "types" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(fixtures, mapped, version)

    def test_part_vi_commands(self):
        fixtures = {p.stem for p in (ledger.ROOT / "fieldwork/reference").glob("*.case")}
        guide = (ledger.ROOT / "fieldwork/reference.md").read_text(encoding="utf-8")
        for command in fixtures:
            self.assertIn(f"](reference/{command}.case)", guide)
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            commands = {key for key, entry in entries.items() if entry["kind"] == "command"}
            self.assertEqual(len(commands), 183)
            self.assertEqual(fixtures, commands, version)
            mapped = {r["id"] for r in reviews if r["version"] == version and r["id"] in commands
                      and "reference" in r["existing"].split() and r["status"] in ("guided", "passed")}
            self.assertEqual(fixtures, mapped)

    def test_part_vi_programs(self):
        reviews = {(r["version"], r["id"]): r for r in
                   ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW)}
        guide = (ledger.ROOT / "fieldwork/utilities.md").read_text(encoding="utf-8")
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            programs = [r for r in entries.values() if r["kind"] in ("client", "server")]
            self.assertEqual(len(programs), 35)
            for entry in programs:
                review = reviews[version, entry["id"]]
                expected = "psql" if entry["title"] == "psql" else "utilities"
                self.assertIn(expected, review["existing"].split())
                self.assertIn(review["status"], ("guided", "passed"))
                if expected == "utilities":
                    self.assertEqual(guide.count("| " + entry["title"] + " "), 1, entry["title"])

    def test_starting_skills(self):
        anchors = [key for keys, skill in ledger.STARTING_SKILLS for key in keys.split()]
        self.assertEqual(len(anchors), len(set(anchors)))
        self.assertTrue(all(skill.strip() for skill in ledger.SUGGESTIONS.values()))
        reviews = {(r["version"], r["id"]): r["prerequisites"]
                   for r in ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW)}
        _, rows, _ = ledger.load()
        for row in rows:
            pair = row["version"], row["id"]
            if pair in reviews:
                self.assertEqual(row["prerequisites"], reviews[pair], pair)
            else:
                self.assertTrue(row["prerequisites"].startswith("Suggested: "), pair)
                self.assertEqual(row["status"], "missing", pair)
                self.assertFalse(any(row[k] for k in ("exercise", "test", "evidence", "reviewer")), pair)

    def test_roadmap_routes(self):
        anchors = [key for keys in ledger.SECTIONS.values() for key in keys.split()]
        self.assertEqual(len(anchors), len(set(anchors)))
        for version in ("17.12", "18.7"):
            entries = ledger.inventory(ledger.ROOT / "manual", version)
            only_18 = {"oauth-validators", "logical-replication-upgrade"}
            self.assertEqual(set(anchors) - entries.keys(), only_18 if version == "17.12" else set())
            expected = {
                "2": "app-psql app-initdb",
                "3": "information-schema catalog/pg_class view-pg-tables errcodes-appendix features limits",
                "5": "xfunc-sql triggers",
                "6": "executor pgwaldump",
                "7": "pgbench",
                "8": "app-ecpg",
                "9": "app-pgcombinebackup/options program/pg_combinebackup app-pgverifybackup",
                "10": "app-pgrewind protocol-replication",
                "11": "app-pg-dumpall upgrading release appendix-obsolete",
                "12": "contrib-prog external-projects",
                "13": "spi-spi-connect logicaldecoding-output-plugin glossary backup-manifest-format",
            }
            if version == "18.7":
                expected["13"] += " oauth-validator-callback-validate"
                expected["11"] += " logical-replication-upgrade"
            for section, keys in expected.items():
                for key in keys.split():
                    self.assertEqual(entries[key]["section"], section, (version, key))
            for entry in entries.values():
                if entry["kind"] in ("chapter", "appendix", "reference", "client", "server"):
                    self.assertIn(entry["id"], ledger.PRIMARY)
                if entry["parent"] and entry["id"] not in ledger.PRIMARY:
                    self.assertEqual(entry["section"], entries[entry["parent"]]["section"], entry["id"])

    def test_authentication_chapter_scope(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            designs = {"gssapi-auth", "sspi-auth", "auth-pam", "auth-bsd"}
            if version == "18.7":
                designs.add("auth-oauth")
            manual = (ledger.ROOT / f"manual/{version}.tsv").read_text(encoding="utf-8")
            topics = {line.split("\t")[0] for line in manual.splitlines()
                      if line.split("\t")[1] == "client-authentication"}
            self.assertTrue(designs <= topics)
            checked = {row["id"]: row for row in reviews if row["version"] == version}
            for key in topics:
                row = checked[key]
                self.assertEqual(row["exercise"], "authentication")
                expected = "explained" if key in designs else "guided"
                self.assertIn(row["status"], (expected, "passed"), (version, key))

    def test_table_kinds_scope(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            topics = {r["id"]: r for r in reviews if r["version"] == version and "tables" in r["existing"].split()}
            self.assertEqual(set(topics), {"catalog-pg-class", "ddl-foreign-data", "ddl-inherit",
                                           "ddl-partitioning-declarative", "sql-createforeigntable",
                                           "sql-createtable/parameters"})
            for row in topics.values():
                self.assertEqual(row["section"], "3")
                self.assertIn(row["status"], ("guided", "passed"))

    def test_partition_scope(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            topics = {r["id"]: r for r in reviews if r["version"] == version and r["exercise"] == "partitions"}
            self.assertEqual(set(topics), {"catalog-pg-partitioned-table", "ddl-partitioning-declarative-maintenance",
                                           "term/sql-altertable/description/b9bb8ae903f9d037",
                                           "term/sql-altertable/description/fa1defdad3eabff1", "ddl-partition-pruning"})
            for key, row in topics.items():
                self.assertEqual(row["section"], "7" if key == "ddl-partition-pruning" else "3")
                self.assertIn(row["status"], ("guided", "passed"))

    def test_view_scope(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            topics = {r["id"]: r for r in reviews if r["version"] == version and "views" in r["existing"].split()}
            self.assertEqual(set(topics), {"ddl-depend", "rules-views-update", "sql-creatematerializedview",
                                           "sql-createview", "sql-dropview", "sql-refreshmaterializedview"})
            for row in topics.values():
                self.assertEqual(row["section"], "3")
                self.assertIn(row["status"], ("guided", "passed"))

    def test_order_model_scope(self):
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        for version in ("17.12", "18.7"):
            topics = {r["id"]: r for r in reviews if r["version"] == version and r["exercise"] == "orders"}
            self.assertEqual(set(topics), {"ddl-constraints-not-null", "ddl-constraints-unique-constraints",
                                           "ddl-depend", "ddl-identity-columns", "rangetypes-constraint",
                                           "sql-set-constraints"})
            for row in topics.values():
                self.assertEqual(row["section"], "3")
                self.assertIn(row["status"], ("guided", "passed"))

    def test_release_smoke_review_scope(self):
        courses = ledger.course(ledger.ROOT)
        exercises = {key for key, item in courses.items() if item["runner"] == "tests/smoke.ts"}
        self.assertEqual(len(exercises), 529)
        reviews = list(ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW))
        reviewed = {r["id"]: r for r in reviews if r["version"] == "18.7"}
        primary = [r for r in reviewed.values() if r["exercise"] in exercises]
        self.assertEqual(len(primary), 161)
        self.assertEqual(reviewed["backup-dump-all"]["exercise"], "backups")
        self.assertEqual(reviewed["sql-createindex-concurrently"]["exercise"], "rollout")
        self.assertEqual(reviewed["streaming-replication-monitoring"]["exercise"], "stream")
        self.assertEqual(reviewed["how-parallel-query-works"]["exercise"], "planner")
        self.assertEqual(reviewed["wal-configuration"]["exercise"], "wal")
        self.assertEqual(reviewed["trigger-definition"]["exercise"], "triggers")
        self.assertEqual(reviewed["locking-deadlocks"]["exercise"], "locks")
        for key in ("sql-commit", "sql-release-savepoint", "sql-listen"):
            self.assertEqual(reviewed[key]["exercise"], "reference")
        self.assertEqual(reviewed["app-psql"]["exercise"], "psql")
        for row in primary:
            if row["status"] == "passed":  # Independent evidence checked by ledger.load().
                continue
            exercise = row["exercise"]
            if courses[exercise]["kind"] == "decision":
                self.assertEqual(row["status"], "explained")
            else:
                self.assertEqual(row["status"], "guided")
        for key in ("role-membership", "runtime-config-logging-what", "ddl-rowsecurity", "ddl-schemas-path"):
            self.assertEqual(reviewed[key]["exercise"], "roles")
            self.assertIn(reviewed[key]["status"], ("guided", "passed"))
        for key in ("auth-pg-hba-conf", "auth-username-maps", "auth-peer", "auth-password", "auth-cert",
                    "ssl-setup", "ssl-client-certificates"):
            for version in ("17.12", "18.7"):
                row = next(r for r in reviews if r["version"] == version and r["id"] == key)
                self.assertEqual(row["exercise"], "authentication")
                self.assertIn(row["status"], ("guided", "passed"))
        # A secondary link to an app task cannot verify a terminal drill.
        self.assertEqual(reviewed["indexes-examine"]["exercise"], "benchmark")
        self.assertEqual(reviewed["indexes-examine"]["status"], "missing")

    def test_links_must_reach_core_in_each_reviewed_release(self):
        courses = {"one": {}, "two": {}}
        complete = dict(version="17.12", scope="core", existing="one two")
        rows = [complete, dict(complete, version="18.7", existing="one")]
        with self.assertRaisesRegex(ValueError, "18.7: unmapped objectives: two"):
            ledger.validate_mappings(courses, rows + [dict(complete, version="18.7", scope="form")])
        ledger.validate_mappings(courses, rows + [dict(complete, version="18.7")])

    def test_only_sourced_absences(self):
        inputs = {"old": {}, "new": {"x": {"source": "x.html"}}}
        item = dict(version="old", id="x", present_in="new", source="x.html", reason="added")
        ledger.validate_exclusions(inputs, [item])
        for bad in (dict(id="unknown"), dict(version="new"), dict(source="other.html"),
                    dict(reason=" "), dict(present_in="old")):
            with self.assertRaisesRegex(ValueError, "unsupported"):
                ledger.validate_exclusions(inputs, [item | bad])

    def test_diff_retains_old_checks(self):
        old = dict(removed=1, changed=1, unchanged=1)
        new = dict(added=1, changed=2, unchanged=1)
        result = {r["id"]: r for r in ledger.changes(
            old, new, {k: dict(test="old") for k in old}, {"changed": dict(test="new")})}
        self.assertEqual(result["changed"]["rerun"], "new | old")
        self.assertEqual(result["removed"]["rerun"], "old")
        self.assertEqual(result["added"]["rerun"], "unmapped")
        self.assertEqual(result["unchanged"]["action"], "retest")


class ReviewTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "audit/passes").mkdir(parents=True)
        (self.root / "runner").write_bytes(b"example")
        self.courses = dict(task=dict(runner="runner", check_source="runner"))
        entry = dict(title="topic", source="topic.html", section="1", area="sql", scope="core")
        self.inventory = {"1.0": {"postgres": entry}}
        self.mapping = dict(version="1.0", id="postgres", section="1", prerequisites="none",
                            existing="task", exercise="task", status="guided", missing_skill="gap",
                            reviewer="", evidence="")

    def expand(self, *reviews):
        return list(ledger.expand(self.root, self.inventory, self.courses, reviews))

    def test_conservative_defaults(self):
        self.assertEqual(self.expand()[0]["status"], "missing")
        self.assertIn("runner", self.expand(self.mapping)[0]["test"])
        self.assertEqual(self.expand(self.mapping | dict(section="8"))[0]["section"], "8")

    def test_suggestions_follow_subject_without_inheriting_review(self):
        entry = dict(self.inventory["1.0"]["postgres"], parent="")
        entries = {"backup": entry, "app-pgcombinebackup": dict(entry, parent="backup"),
                   "options": dict(entry, parent="app-pgcombinebackup")}
        self.inventory = {"1.0": entries, "2.0": entries}
        rows = {(r["version"], r["id"]): r["prerequisites"]
                for r in self.expand(dict(self.mapping, id="app-pgcombinebackup"))}
        self.assertEqual(rows["1.0", "app-pgcombinebackup"], "none")
        self.assertIn("restore destination", rows["1.0", "backup"])
        self.assertIn("manifest", rows["2.0", "app-pgcombinebackup"])
        for version in self.inventory:
            self.assertEqual(rows[version, "options"], rows["2.0", "app-pgcombinebackup"])

    def test_invalid_mappings(self):
        with self.assertRaises(ValueError):
            self.expand(self.mapping, self.mapping)
        for bad in (dict(section="16"), dict(existing="unknown"), dict(exercise="unknown"),
                    dict(id="wrong"), dict(version="2"), dict(status="excluded"), dict(status="passed"),
                    dict(status="passed", missing_skill="", reviewer="A", evidence="absent")):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.expand(self.mapping | bad)

    def test_case_fingerprints(self):
        for lab in ("reference", "types", "functions", "locale", "portability"):
            self.courses["task"]["check_source"] = f"fieldwork/{lab}.sh"
            folder = self.root / "fieldwork" / lab
            folder.mkdir(parents=True)
            (folder.parent / f"{lab}.sh").write_bytes(b"runner")
            (folder / "first.case").write_bytes(b"select")
            case = folder / "second.case"
            case.write_bytes(b"values")
            original = self.expand(self.mapping)[0]["fingerprint"]
            case.write_bytes(b"changed")
            self.assertNotEqual(self.expand(self.mapping)[0]["fingerprint"], original)
            case.unlink()
            self.assertNotEqual(self.expand(self.mapping)[0]["fingerprint"], original)

    def test_reopen(self):
        mapping = self.mapping | dict(status="passed", evidence="audit/passes/review.json",
                                      missing_skill="", reviewer="reviewer")
        proof = dict(mapping, fingerprint=self.expand(self.mapping)[0]["fingerprint"],
                     independent=True, learner="other", verdict="passed", explanation="sample",
                     result="sample", artifact="audit/passes/example", sha256=sha256(b"test").hexdigest())
        artifact = self.root / proof["artifact"]
        artifact.write_bytes(b"test")
        record = self.root / mapping["evidence"]
        for bad in (dict(independent=False), dict(learner="reviewer"), dict(version="0"),
                    dict(sha256="wrong"), dict(verdict="failed")):
            record.write_text(json.dumps(proof | bad))
            with self.assertRaises(ValueError):
                self.expand(mapping)
        record.write_text(json.dumps(proof))
        self.assertEqual(self.expand(mapping)[0]["status"], "passed")
        (self.root / "runner").write_bytes(b"modified")
        with self.assertRaisesRegex(ValueError, "reopen"):
            self.expand(mapping)
        (self.root / "runner").write_bytes(b"example")
        self.inventory["1.0"]["postgres"]["title"] = "modified"
        with self.assertRaisesRegex(ValueError, "reopen"):
            self.expand(mapping)
