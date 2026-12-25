"""Offline checks for the per-release object inventory."""

from collections import Counter
from hashlib import sha256
from pathlib import Path
import unittest


class ObjectTest(unittest.TestCase):
    def test_releases(self):
        common = dict(type=107, spelling=43, operator=799, message=79, payload=1,
                      catalog=68, program=37)
        for release, counts in [
            ("17.12", dict(function=3320, cast=229, view=143, module=52, setting=419, form=1537)),
            ("18.7", dict(function=3403, cast=235, view=145, module=54, setting=444, form=1563)),
        ]:
            with self.subTest(release=release):
                root = Path(__file__).parent
                structure = (root / (release + ".tsv")).read_text(encoding="utf-8")
                pages = {}
                for line in structure.splitlines()[1:]:
                    key, _, _, _, source = line.split("\t")
                    pages[key] = source.split("#")[0]
                table = (root / (release + ".objects.tsv")).read_text(encoding="utf-8")
                header, *lines = table.splitlines()
                self.assertEqual(header, "id\tparent\tkind\ttitle\tdetail\tsource")
                kinds = Counter()
                objects = {}
                modules = {}
                members = {}
                for line in lines:
                    key, parent, kind, title, detail, source = line.split("\t")
                    self.assertNotIn(key, objects)
                    self.assertTrue(title)
                    self.assertTrue(key.startswith(kind + "/"))
                    self.assertEqual(pages[parent], source.split("#")[0])
                    self.assertRegex(source, r"^[a-z0-9_.-]+\.html(?:#[\w.-]+)?$")
                    if kind == "form":
                        digest = sha256(title.encode()).hexdigest()[:16]
                        self.assertEqual(key, f"form/{parent}/{digest}")
                    elif kind == "cast":
                        self.assertRegex(detail, "^[iae]/[fbi]$")
                    objects[key] = parent
                    if key.startswith(f"{kind}/extension/"):
                        _, _, owner, signature = key.split("/", 3)
                        self.assertEqual(signature, title)
                        self.assertTrue(detail)
                        members[key] = (owner, parent, source)
                    else:
                        kinds[kind] += 1
                        if kind == "module" and detail:
                            self.assertRegex(detail, r"^\d+\.\d+$")
                            modules[title] = (parent, source)
                self.assertEqual(list(objects), sorted(objects))
                self.assertEqual(kinds, common | counts)
                self.assertEqual(len(modules), 44 if release == "17.12" else 45)
                self.assertEqual({owner for owner, _, _ in members.values()}, modules.keys())
                for owner, parent, source in members.values():
                    self.assertEqual(modules[owner], (parent, source))
                self.assertEqual(Counter(key.split("/")[0] for key in members),
                                 dict(function=1105 if release == "17.12" else 1136, operator=327, cast=31))
                self.assertEqual("function/extension/pg_logicalinspect/pg_get_logical_snapshot_info(text)" in members,
                                 release == "18.7")
                for key, parent in {
                    "function/extension/pgcrypto/digest(text,text)": "pgcrypto",
                    "function/extension/pgcrypto/digest(bytea,text)": "pgcrypto",
                    "function/extension/refint/check_primary_key()": "contrib-spi-refint",
                    "operator/extension/hstore/->(hstore,text)": "hstore",
                    "operator/extension/hstore/->(hstore,text[])": "hstore",
                    "cast/extension/hstore/hstore AS jsonb": "hstore",
                    "function/length(text)": "functions-string",
                    "function/length(bytea)": "functions-binarystring",
                    "operator/+(integer,integer)": "functions-math",
                    "message/wire/Bind": "protocol-message-formats",
                    "message/stream/XLogData": "protocol-replication",
                    "message/logical/Stream Prepare": "protocol-logicalrep-message-formats",
                    "payload/logical/TupleData": "protocol-logicalrep-message-formats",
                    "module/refint": "contrib-spi-refint",
                    "program/vacuumlo": "vacuumlo",
                    "view/information_schema.columns": "infoschema-columns",
                }.items():
                    self.assertEqual(objects[key], parent)
                self.assertIn("setting/debug_print_plan", objects)
                self.assertIn("setting/trace_locks", objects)
                self.assertEqual("module/pg_overexplain" in objects, release == "18.7")
