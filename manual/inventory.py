"""Index a release's built DocBook manual using only Python's standard library."""

import argparse
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

PAGES = {
    "book", "legalnotice", "preface", "part", "chapter", "appendix",
    "sect1", "reference", "refentry", "bibliography", "index",
}
SECTIONS = {
    "sect2", "sect3", "sect4", "sect5", "simplesect", "refsynopsisdiv",
    "refsect1", "refsect2", "refsect3", "bibliodiv",
}
REFERENCE_KINDS = {
    "sql-commands": "command",
    "reference-client": "client",
    "reference-server": "server",
    "ecpg-sql-commands": "ecpg",
    "contrib-prog-client": "program",
}


def label(element):
    return " ".join("".join(element.itertext()).replace("\u200b", "").split())


def slug(title):
    return re.sub("[^a-z0-9]+", "-", title.lower()).strip("-")


def inventory(directory, version):
    book = ET.parse(directory / "postgres-full.xml").getroot()
    if book.findtext("bookinfo/productnumber") != version:
        raise ValueError(f"Expected PostgreSQL {version}")
    pages = set()
    seen = set()

    def row(key, parent, kind, title, path):
        if not key or key in seen or not title:
            raise ValueError((key, parent, kind, title, path))
        seen.add(key)
        return "\t".join((key, parent, kind, title, path)) + "\n"

    def walk(node, parent="", page="", sections=None):
        kind = node.tag
        key = node.get("id", "").lower()
        if kind in PAGES:
            page = "index.html" if kind == "book" else key + ".html"
            pages.add(page)
            html = ET.parse(directory / "html" / page)
            title = label(html.find(".//{*}title"))
            sections = iter(el for el in html.iter("{http://www.w3.org/1999/xhtml}div")
                            if el.get("class") in SECTIONS)
            if kind == "refentry":
                kind = REFERENCE_KINDS.get(parent, "refentry")
            yield row(key, parent, kind, title, page)
            for alias in node.findall("refnamediv/refname")[1:]:
                name = label(alias)
                yield row(key + "/" + slug(name), key, "alias", name, page)
            parent = key
        elif kind in SECTIONS:
            # DocBook renders anonymous reference headings with positional anchors.
            # Pair them in document order, but keep those numbers out of the ID.
            section = next(sections)
            anchor = section.get("id", "")
            if section.get("class") != kind or (key and anchor.lower() != key):
                raise ValueError((page, kind, key, section.attrib))
            heading = next(el for el in section.iter() if re.search(r"}h[1-6]$", el.tag))
            title = label(heading).removesuffix(" #")
            parent_key = key or parent + "/" + slug(title)
            yield row(parent_key, parent, kind, title, page + ("#" + anchor if anchor else ""))
            parent = parent_key
        for child in node:
            yield from walk(child, parent, page, sections)
        if node.tag in PAGES and next(sections, None) is not None:
            raise ValueError(f"Unmatched HTML sections in {page}")

    yield "id\tparent\tkind\ttitle\tsource\n"
    yield from walk(book)
    unmatched = pages ^ {path.name for path in (directory / "html").glob("*.html")}
    if unmatched:
        raise ValueError(f"Unmatched pages: {unmatched}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("directory", type=Path, help="Built doc/src/sgml directory")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    data = "".join(inventory(args.directory, args.version)).encode()
    target = Path(__file__).with_name(args.version + ".tsv")
    if args.check:
        if data != target.read_bytes():
            sys.exit(f"{target} differs from the release manual")
    else:
        target.write_bytes(data)
