"""Index rendered syntax and passages to review for variants and portability."""

import argparse
from collections import defaultdict
from hashlib import sha256
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

from inventory import SECTIONS, label

HERE = Path(__file__).parent
REFERENCE = {"command", "ecpg", "client", "server", "program"}
SYSTEM = (
    r"(?-i:Windows)|Win32|Win64|Microsoft|MSVC|MinGW|Cygwin|Visual Studio|Unix|Linux|"
    r"Solaris|AIX|macOS|Darwin|BSD|FreeBSD|OpenBSD|NetBSD|DragonFly|HP-UX|illumos")
PLATFORM = re.compile(
    rf"\b(?:{SYSTEM}|"
    r"POSIX|glibc|musl|x86|ARM64|aarch64|32-bit|64-bit|platforms?|operating systems?|"
    r"compile[- ]time|build[- ]time|(?:built|compiled|configured|linked) (?:with|without|for)|"
    r"(?:build|configure) options?|(?:not |only )?available (?:on|if|when)|"
    r"(?:not |only )supported (?:on|if|when)|requires? .*?support)\b|--with(?:out)?-", re.I)
QUALIFICATION = re.compile(r"\b(?:(?:available|supported) (?:on|if|when)|requires?|only)\b", re.I)
ALTERNATIVE = re.compile(
    r"\b(?:synonyms?|alias(?:es)?|alternative(?:ly)?|shorthand|abbreviat\w*|spelling\w*|"
    r"(?:another|other|equivalent|short|long|older|obsolete|non-?standard) (?:form|syntax)|"
    r"(?:can|may|could) (?:also |optionally )?(?:be )?(?:written|specified|omitted|used instead)|"
    r"(?:also|still) (?:accept\w*|allow\w*|supported|valid)|"
    r"(?:same|equivalent) (?:as|to)|instead of|backward compatibility|"
    r"optional key ?words?|noise words?|allows? it to be omitted|"
    r"key ?words? (?:\w+ )?(?:is|are) (?:usually )?(?:optional|ignored|unnecessary|allowed for SQL conformance)|"
    r"(?:words|names|types|keywords) \w+ and \w+ are equivalent|are always equivalent|"
    r"are equivalent(?=:)|equivalent standard SQL command|or,? equivalently|"
    r"can (?:also write|equivalently be written))\b", re.I)


def synopsis(node):
    """Keep boundaries between productions and indented continuations."""
    raw = "".join(node.itertext()).replace("\u200b", "").strip()
    # Split repeated starts such as ALTER TABLE and shared "where" definitions.
    start = re.match(r"[A-Z]+\b", raw)
    blocks = re.split(r"\n(?=" + start.group() + r"\b|where )", raw) if start else [raw]
    for block in blocks:
        yield " ↵ ".join(" ".join(line.split()) for line in block.splitlines() if line.strip())


def variants(directory, version):
    pages = defaultdict(list)
    for line in (HERE / (version + ".tsv")).read_text(encoding="utf-8").splitlines()[1:]:
        key, _, kind, _, source = line.split("\t")
        if kind != "alias":
            pages[source.split("#")[0]].append((key, kind, source))

    rows = {}

    def add(parent, kind, text, context, source):
        detail = context + "\t" + text
        digest = sha256(detail.encode()).hexdigest()[:16]
        key = f"{kind}/{parent}/{digest}"
        row = "\t".join((key, parent, kind, detail, source)) + "\n"
        if not text or rows.setdefault(key, row) != row:
            raise ValueError(key)

    for page, sections in pages.items():
        root = ET.parse(directory / "html" / page)
        if page == "index.html" and label(root.find(".//{*}title")) != f"PostgreSQL {version} Documentation":
            raise ValueError(f"Expected PostgreSQL {version}")
        headings = iter(sections)
        page_id, page_kind, page_link = next(headings)
        reference = page_kind in REFERENCE
        pending = {n for n in root.iter() if n.get("class") in {"synopsis", "cmdsynopsis"}}

        def walk(node, parent, link, context="", example=""):
            tag = node.tag.split("}")[-1]
            style = node.get("class")
            if tag == "div" and style in SECTIONS:
                parent, expected, link = next(headings)
                if expected != style or link != page + ("#" + node.get("id") if node.get("id") else ""):
                    raise ValueError(parent)
            if node in pending:
                pending.remove(node)
                for text in synopsis(node):
                    add(parent, "synopsis", text, context, link)
                return
            if tag == "dt":
                terms = [label(t).removesuffix(" #") for t in node if t.get("class") == "term"]
                if terms:
                    context = " | ".join(terms)
                    if node.get("id"):
                        link = page + "#" + node.get("id")
                    if reference:
                        add(parent, "term", context, "", link)
                return context, link
            if tag == "p":
                text = label(node)
                # Some compiler and kernel instructions name the OS only in the term.
                if PLATFORM.search(text) or (" " in text and re.fullmatch(SYSTEM, context, re.I)):
                    add(parent, "platform", text + example, context, link)
                if ALTERNATIVE.search(text):
                    add(parent, "alternative", text + example, context, link)
                return
            if tag == "tbody":
                # Plain data cells can carry restrictions without a paragraph.
                # Require a qualification to avoid indexing names like Windows CP1252.
                for row in node.findall("{*}tr"):
                    cells = []
                    for cell in row:
                        text = label(cell)
                        if (cell.tag.endswith("}td") and not cell.findall(".//{*}p")
                                and PLATFORM.search(text) and QUALIFICATION.search(text)):
                            add(parent, "platform", text, " | ".join(cells) or context, link)
                        cells.append(text)
            target = link
            for i, child in enumerate(node):
                if child.tag.endswith("}dt"):
                    context, target = walk(child, parent, link)
                elif style == "refsynopsisdiv" and child.tag.endswith("}p"):
                    walk(child, parent, link)
                    context = label(child)
                else:
                    example = ""
                    if (child.tag.endswith("}p") and i + 1 < len(node)
                            and node[i + 1].tag.endswith("}pre")):
                        text = label(child)
                        # A short comparison can sit between two SQL examples.
                        if (text in {"or equivalently", "can equivalently be written as:"}
                                and i and node[i - 1].tag.endswith("}pre")):
                            walk(child, parent, target, label(node[i - 1]), " ↵ " + label(node[i + 1]))
                            continue
                        if text.endswith(":"):
                            example = " ↵ " + label(node[i + 1])
                    walk(child, parent, target, context, example)

        walk(root.getroot(), page_id, page_link)
        if pending or next(headings, None):
            raise ValueError(page)
    yield "id\tparent\tkind\tcontext\ttext\tsource\n"
    for key in sorted(rows):
        yield rows[key]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("directory", type=Path, help="Built doc/src/sgml directory")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    data = "".join(variants(args.directory, args.version)).encode()
    target = HERE / (args.version + ".variants.tsv")
    if args.check:
        if data != target.read_bytes():
            sys.exit(f"{target} differs from the release manual")
    else:
        target.write_bytes(data)
