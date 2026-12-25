"""Expand grouped DocBook entries and join the built-in and extension catalogs."""

import argparse
from collections import defaultdict
from functools import lru_cache
from hashlib import sha256
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

from inventory import label

HERE = Path(__file__).parent


def syntax(element):
    """Keep optional arguments and result types without invisible index entries."""
    def render(node):
        if node.tag == "indexterm":
            return ""
        text = (node.text or "") + "".join(render(c) + (c.tail or "") for c in node)
        if node.tag == "returnvalue":
            return " → " + text
        if node.tag == "optional":
            return "[" + text + "]"
        return text

    raw = render(element).replace("\u200b", "").strip()
    if element.tag == "synopsis":
        # Several prototypes can share one block. Leave indented continuations,
        # CASE, and SQL/JSON clauses attached to their leading line.
        parts = re.split(
            r"\n(?=\w+\s*\(|CURRENT_|LOCALTIME|boolean |NOT boolean|a IS |"
            r"expression (?:IS|NOTNULL|operator)|boolean_expression |string |"
            r"\(start1,|row_constructor operator)", raw)
    else:
        parts = [raw]
    for part in parts:
        yield " ".join(part.split())


def expand(version, directory, catalog):
    book = ET.parse(directory / "postgres-full.xml").getroot()
    major, minor = map(int, version.split("."))
    lines = iter(catalog.read_text().splitlines())
    if (book.findtext("bookinfo/productnumber") != version or
            next(lines) != f"release\t{major * 10000 + minor}\t"):
        raise ValueError("Release mismatch")
    sections = {}
    relations = {}
    programs = {}
    for line in (HERE / (version + ".tsv")).read_text().splitlines()[1:]:
        key, parent, kind, title, source = line.split("\t")
        sections[key] = source
        if parent in {"catalogs", "views", "information-schema", "monitoring-stats"}:
            relations[parent, title.split()[-1]] = key
        if kind in {"client", "server", "program"}:
            programs[title] = key

    @lru_cache(None)
    def anchors(page):
        return {e.get("id") for e in ET.parse(directory / "html" / page).iter()}

    rows = {}
    parents = {child: node for node in book.iter() for child in node}
    ids = {e.get("id"): e for e in book.iter() if e.get("id")}

    def location(node):
        if isinstance(node, str):
            return node, sections[node]
        fragments = []
        while node.get("id", "").lower() not in sections:
            if node.get("id"):
                fragments.append(node.get("id").upper())
            node = parents[node]
        key = node.get("id").lower()
        page = sections[key].split("#")[0]
        for fragment in fragments:
            if fragment in anchors(page):
                return key, page + "#" + fragment
        return key, sections[key]

    def add(kind, title, detail, node, identity=None):
        key = kind + "/" + (identity or title)
        parent, source = location(node)
        if key in rows or not title:
            raise ValueError(key)
        rows[key] = "\t".join((key, parent, kind, title, detail, source)) + "\n"

    for name, key in programs.items():
        add("program", name, "", key)
    modules = {}
    installed = {}
    for module in ids["contrib"].findall("sect1") + ids["contrib-spi"].findall("sect2"):
        name = label(module.find("title")).split()[0]
        if name in modules:
            raise ValueError("Duplicate module " + name)
        modules[name] = module

    for family, section in [("wire", "protocol-message-formats"),
                            ("logical", "protocol-logicalrep-message-formats"),
                            ("stream", "protocol-replication")]:
        path = ".//term" if family == "stream" else "variablelist/varlistentry/term"
        for term in ids[section].findall(path):
            name, _, direction = label(term).partition(" (")
            if family == "stream" and direction not in {"B)", "F)"}:
                continue
            kind = "payload" if name == "TupleData" else "message"
            add(kind, name, direction.rstrip(")"), term, family + "/" + name)

    settings = {}
    for section in ("runtime-config", "contrib"):
        for term in ids[section].findall(".//varlistentry/term/varname"):
            name = label(term).lower()
            if section == "runtime-config" or "." in name:
                settings[name] = term

    # SQL constructs and polymorphic signatures need not have a single catalog
    # identity. Preserve each distinct spelling within its named section.
    functions = defaultdict(list)
    forms = {}
    operators = defaultdict(list)
    for section in ("functions", "contrib", "monitoring", "largeobjects"):
        if section not in ids:
            continue
        chapter = ids[section]
        signatures = chapter.findall('.//tbody//para[@role="func_signature"]')
        if section == "functions":
            signatures += ids["functions-comparison-op-table"].findall(".//tbody/row/entry[1]")
            signatures += chapter.findall(".//synopsis")
        if section == "contrib":
            signatures += chapter.findall(".//term[function]")
        for sig in signatures:
            key, _ = location(sig)
            for text in syntax(sig):
                forms.setdefault((key, text), sig)
                if section != "contrib":
                    match = re.match(r'(\w+)\s*\(', text)
                    if match:
                        functions[match[1].lower()].append((text, sig))
                    for op in sig.findall("literal"):
                        operators[label(op)].append((text, sig))
        if section == "contrib":
            for sig in chapter.iter("synopsis"):
                for text in syntax(sig):
                    if re.match(r"\w+\s*\(", text):
                        forms.setdefault((location(sig)[0], text), sig)
    for (key, text), sig in forms.items():
        digest = sha256(text.encode()).hexdigest()[:16]
        add("form", text, "", sig, key + "/" + digest)

    type_docs = {}
    for table in ("datatype-table", "datatype-pseudotypes-table", "datatype-oid-table"):
        for row in ids[table].findall(".//tbody/row"):
            entry = row.find("entry")
            name = re.sub(r" \[ (?:\(.*?\)|fields) \]", "", label(entry)).replace("[ without time zone ]", "without time zone")
            type_docs[name] = row
            if table == "datatype-table":
                add("spelling", label(entry), label(row[1]), row, name)

    for name in ("name", '"char"'):
        type_docs[name] = ids["datatype-character-special-table"]
    type_docs["jsonpath"] = "datatype-jsonpath"
    for name in ("xid", "cid", "tid"):
        type_docs[name] = "ddl-system-columns"

    for line in lines:
        kind, title, detail, *owner = line.split("\t")
        if owner:
            extension, = owner
            if extension not in installed or kind not in {"function", "operator", "cast"}:
                raise ValueError(line)
            add(kind, title, detail, modules[extension], f"extension/{extension}/{title}")
            continue
        if kind == "extension":
            if title not in modules or title in installed or not detail:
                raise ValueError(line)
            installed[title] = detail
            continue
        name, _, args = title.partition("(")
        identity = title
        if kind in {"function", "operator"}:
            if kind == "function":
                candidates = functions[name.strip('"')]
                node = "catalog-pg-proc"
            else:
                candidates = operators[name]
                node = "catalog-pg-operator"
            # Match specific types first, then a unique family page for
            # polymorphic arguments, with the catalog as the final fallback.
            types = args[:-1].split(",")
            numeric = {"NONE", "smallint", "integer", "bigint", "numeric", "real", "double precision"}
            for text, sig in candidates:
                inputs = text.partition("→")[0].strip()
                if kind == "operator":
                    exact = inputs == f"{types[0]} {name} {types[1]}".removeprefix("NONE ")
                    if not exact:
                        continue
                if all(t in inputs for t in types if t != "NONE"):
                    node = sig
                    break
            else:
                if kind == "operator" and set(types) <= numeric and name in {
                        "+", "-", "*", "/", "%", "^", "|/", "||/", "@", "&", "|", "#", "~", "<<", ">>"}:
                    node = ids["functions-math-op-table"]
                elif len({location(sig)[0] for _, sig in candidates}) == 1:
                    node = candidates[0][1]
                elif name in {"=", "<", "<=", ">", ">=", "<>"}:
                    node = ids["functions-comparison-op-table"]
        elif kind == "cast":
            node = "catalog-pg-cast"
        elif kind == "type":
            node = type_docs.get(title, "catalog-pg-type")
            if title.endswith("range") and not title.startswith("any"):
                node = "rangetypes-builtin"
        elif kind == "setting":
            identity = title.lower()
            node = settings.pop(identity, "view-pg-settings")
        elif detail == "information_schema":
            identity = detail + "." + title
            node = relations.get(("information-schema", title), "information-schema")
        elif kind == "catalog":
            node = relations["catalogs", title]
        elif kind == "view":
            if title.startswith("pg_stat_progress_"):
                node = title[17:].replace("_", "-") + "-progress-reporting"
            else:
                node = relations.get(("views", title)) or relations.get(
                    ("monitoring-stats", title), "monitoring-stats-views")
        else:
            raise ValueError(line)
        add(kind, title, detail, node, identity)
    if not installed:
        raise ValueError("Missing extension catalog")
    for name, module in modules.items():
        add("module", name, installed.get(name, ""), module)
    for name, node in settings.items():
        add("setting", name, "module" if "." in name else "manual only", node)
    yield "id\tparent\tkind\ttitle\tdetail\tsource\n"
    for key in sorted(rows):
        yield rows[key]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("directory", type=Path)
    parser.add_argument("catalog", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    result = "".join(expand(args.version, args.directory, args.catalog)).encode()
    target = HERE / (args.version + ".objects.tsv")
    if args.check:
        if result != target.read_bytes():
            sys.exit(f"{target} differs from the manual and catalog")
    else:
        target.write_bytes(result)
