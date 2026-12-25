"""Offline checks for the checked-in release inventories."""

from collections import Counter
from pathlib import Path
import unittest


class InventoryTest(unittest.TestCase):
    def test_releases(self):
        for release, chapters, pages, entries in [
            ("17.12", 69, 1144, 4320),
            ("18.7", 70, 1149, 4367),
        ]:
            with self.subTest(release=release):
                path = Path(__file__).with_name(release + ".tsv")
                header, *rows = path.read_text(encoding="utf-8").splitlines()
                self.assertEqual(header, "id\tparent\tkind\ttitle\tsource")
                self.assertEqual(len(rows), entries)
                kinds = Counter()
                sources = {}
                for line in rows:
                    key, parent, kind, title, source = line.split("\t")
                    self.assertRegex(key, r"^[a-z0-9_.-]+(?:/[a-z0-9-]+)*$")
                    self.assertNotIn(key, sources)
                    if key == "postgres":
                        self.assertEqual((parent, title), ("", f"PostgreSQL {release} Documentation"))
                    else:
                        self.assertIn(parent, sources)
                    self.assertTrue(title)
                    self.assertRegex(source, r"^[a-z0-9_.-]+\.html(?:#[\w.-]+)?$")
                    if "#" in source:
                        self.assertIn(source.split("#")[0], sources.values())
                    sources[key] = source
                    kinds[kind] += 1
                self.assertEqual(len({s.split("#")[0] for s in sources.values()}), pages)
                for kind, expected in {
                    "chapter": chapters, "appendix": 15, "part": 8, "command": 183,
                    "client": 21, "server": 14, "ecpg": 17, "program": 2,
                }.items():
                    self.assertEqual(kinds[kind], expected, kind)
                self.assertIn("release-" + release.replace(".", "-"), sources)
                self.assertEqual(sources["sql-select/with"], "sql-select.html")
                self.assertEqual(sources["sql-with"], "sql-select.html#SQL-WITH")
                self.assertEqual(sources["bookindex"], "bookindex.html")
                self.assertEqual(sources["biblio"], "biblio.html")
