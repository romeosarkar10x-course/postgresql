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
        self.assertEqual(len(courses), 558)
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

    def test_release_smoke_review_scope(self):
        courses = ledger.course(ledger.ROOT)
        exercises = {key for key, item in courses.items() if item["runner"] == "tests/smoke.ts"}
        self.assertEqual(len(exercises), 529)
        reviews = ledger.rows(ledger.ROOT / "manual/reviews.tsv", ledger.REVIEW)
        reviewed = {r["id"]: r for r in reviews if r["version"] == "18.7"}
        primary = [r for r in reviewed.values() if r["exercise"] in exercises]
        self.assertEqual(len(primary), 183)
        for row in primary:
            if row["status"] == "passed":  # Independent evidence checked by ledger.load().
                continue
            exercise = row["exercise"]
            if exercise == "optional-code":  # Explicitly asks about PostgreSQL 17.
                self.assertEqual(row["status"], "missing")
            elif courses[exercise]["kind"] == "decision":
                self.assertEqual(row["status"], "explained")
            else:
                self.assertEqual(row["status"], "guided")
        # A secondary link to an app task cannot verify a terminal drill.
        self.assertEqual(reviewed["ddl-rowsecurity"]["exercise"], "operations")
        self.assertEqual(reviewed["ddl-rowsecurity"]["status"], "missing")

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
        self.inventory = {"1.0": {"topic": entry}}
        self.mapping = dict(version="1.0", id="topic", section="1", prerequisites="none",
                            existing="task", exercise="task", status="guided", missing_skill="gap",
                            reviewer="", evidence="")

    def expand(self, *reviews):
        return list(ledger.expand(self.root, self.inventory, self.courses, reviews))

    def test_conservative_defaults(self):
        self.assertEqual(self.expand()[0]["status"], "missing")
        self.assertIn("runner", self.expand(self.mapping)[0]["test"])

    def test_invalid_mappings(self):
        with self.assertRaises(ValueError):
            self.expand(self.mapping, self.mapping)
        for bad in (dict(section="16"), dict(existing="unknown"), dict(exercise="unknown"),
                    dict(id="wrong"), dict(version="2"), dict(status="excluded"), dict(status="passed"),
                    dict(status="passed", missing_skill="", reviewer="A", evidence="absent")):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.expand(self.mapping | bad)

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
        self.inventory["1.0"]["topic"]["title"] = "modified"
        with self.assertRaisesRegex(ValueError, "reopen"):
            self.expand(mapping)
