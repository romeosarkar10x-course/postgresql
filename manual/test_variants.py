"""Offline checks for the rendered manual excerpts."""

from collections import Counter
from hashlib import sha256
from pathlib import Path
import unittest


class VariantsTest(unittest.TestCase):
    def test_variants(self):
        for version, counts in [
            ("17.12", dict(synopsis=1193, term=2438, alternative=1591, platform=926)),
            ("18.7", dict(synopsis=1198, term=2501, alternative=1640, platform=910)),
        ]:
            with self.subTest(version=version):
                directory = Path(__file__).parent
                sections = (directory / f"{version}.tsv").read_text(encoding="utf-8")
                pages = {}
                references = set()
                for line in sections.splitlines()[1:]:
                    key, _, kind, _, source = line.split("\t")
                    pages[key] = source.partition("#")[0]
                    if kind in {"command", "ecpg", "program", "client", "server"}:
                        references.add(source)

                data = (directory / f"{version}.variants.tsv").read_text(encoding="utf-8")
                header, *lines = data.splitlines()
                self.assertEqual(header, "id\tparent\tkind\tcontext\ttext\tsource")
                kinds = Counter()
                previous = ""
                synopses = set()
                for line in lines:
                    key, parent, kind, context, text, source = line.split("\t")
                    self.assertGreater(key, previous)
                    previous = key
                    digest = sha256((context + "\t" + text).encode()).hexdigest()[:16]
                    self.assertEqual(key, f"{kind}/{parent}/{digest}")
                    self.assertTrue(text.strip())
                    self.assertEqual(source.partition("#")[0], pages[parent])
                    kinds[kind] += 1
                    if kind == "synopsis":
                        synopses.add(pages[parent])
                self.assertEqual(kinds, counts)
                self.assertEqual(references - synopses, set())
                self.assertEqual("platform\tclosed | boolean\tTrue if this connection is closed" in data,
                                 version == "18.7")
                self.assertNotIn("platform\tSolaris\tor\t", data)
                self.assertNotIn("platform\t\t17.6. Supported Platforms\t", data)
                for excerpt in [
                    "platform\tmacOS\tSHMMAX can only be set to a multiple of 4096.",
                    "platform\tOpenBSD\tThe compiler flag to create PIC is -fPIC.",
                    "ALTER TABLE [ IF EXISTS ] name ↵ SET SCHEMA new_schema",
                    "where action is one of: ↵ ADD [ COLUMN ]",
                    "term\t\t-a | --echo-all\tapp-psql.html#APP-PSQL-OPTION-ECHO-ALL",
                    "alternative\tWORK | TRANSACTION\tOptional key words. They have no effect.",
                    "alternative\tPROCEDURAL\tThis is a noise word.",
                    "alternative\t\tThe key word ROW is optional when there is more than one expression",
                    "alternative\t\tThe types decimal and numeric are equivalent.",
                    "alternative\tfunction_name\tIn the syntax of CREATE TRIGGER, the keywords FUNCTION "
                    "and PROCEDURE are equivalent",
                    "alternative\tUPDATE MY_TABLE SET A = 5;\tcan equivalently be written as: ↵ "
                    "uPDaTE my_TabLE SeT a = 5;",
                    'alternative\tSELECT a < b COLLATE "de_DE" FROM test1;\tor equivalently ↵ '
                    'SELECT a COLLATE "de_DE" < b FROM test1;',
                    "alternative\tTEMP\tAlternative spelling for TEMPORARY.",
                    "platform\thostssl\tTo make use of this option the server must be built with SSL support.",
                    "synopsis\tOn Microsoft Windows, also:\tpg_ctl register",
                    "synopsis\tOn Microsoft Windows, also:\tpg_ctl unregister",
                ]:
                    self.assertIn(excerpt, data, msg=excerpt)
