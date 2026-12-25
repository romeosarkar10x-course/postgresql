# PostgreSQL manual inventory

Recorded on **2026-12-25** for the installed releases. These are structural entries for the
[coverage roadmap](../TODO.md). Entry counts measure manual structure only. Individual objects on grouped pages, syntax
variants, platform restrictions and evidence of mastery still need separate review.

| Release            | Pinned source                                            | Online manual base                        | HTML pages | Chapters | Entries |
| ------------------ | -------------------------------------------------------- | ----------------------------------------- | ---------: | -------: | ------: |
| [17.12](17.12.tsv) | [Archive](https://ftp.postgresql.org/pub/source/v17.12/) | [17](https://www.postgresql.org/docs/17/) |      1,144 |       69 |   4,320 |
| [18.7](18.7.tsv)   | [Archive](https://ftp.postgresql.org/pub/source/v18.7/)  | [18](https://www.postgresql.org/docs/18/) |      1,149 |       70 |   4,367 |

Each UTF-8 tab-separated file follows manual order. Use the filename's version and the row's `id` together as the key.
Named entries use lowercase DocBook IDs. Anonymous sections and aliases use the parent ID plus a slug of the heading or
name. These survive changes to chapter numbers and generated HTML anchors. Review renamed headings when diffing
releases. The root `postgres` has an empty `parent`.

`kind` follows DocBook except for reference entries classified by their containing section. Each release has 183 SQL
command pages (`command`), 21 client and 14 server applications (`client`, `server`), 17 ECPG statements (`ecpg`) and
two additional programs (`program`). Extra reference names such as TABLE and WITH under SELECT have `alias` rows.
`title` includes the printed numbering where present.

Resolve `source` against the release's built `doc/src/sgml/html/` directory or the online manual base above. For
example, `sql-with` points to the [WITH clause](https://www.postgresql.org/docs/18/sql-select.html#SQL-WITH) in 18.
Synopses and aliases share the enclosing page. Online copies follow the latest minor release and positional anchors may
move. Use the local build for exact comparisons.

## Reproduce and check

Run `python3 -B -m unittest discover manual` from the repository root for offline checks of both tables.

For full verification, use Python 3.9+, curl, GNU Make, a C compiler, Bison, Flex, Perl, tar with bzip2, sha256sum,
xmllint, xsltproc, DocBook XML 4.5 and the DocBook XSL stylesheets with local XML catalogs. The [checksums](SHA256SUMS)
come from the archives' adjacent `.sha256` files. Build in a fresh directory to avoid stale pages. No PostgreSQL server
or database is required.

```sh
set -eu
manual="$PWD/manual"
work=$(mktemp -d)
cd "$work"
for version in 17.12 18.7; do
    curl -fSLO "https://ftp.postgresql.org/pub/source/v$version/postgresql-$version.tar.bz2"
done
sha256sum -c "$manual/SHA256SUMS"
for version in 17.12 18.7; do
    tar -xf "postgresql-$version.tar.bz2"
    (
        cd "postgresql-$version"
        ./configure --without-icu --without-readline --without-zlib
        make -C doc/src/sgml html
        python3 "$manual/inventory.py" "$version" doc/src/sgml --check
    )
done
```

The generator matches DocBook sections to rendered HTML in order, checks named anchors and page coverage, rejects
duplicate IDs and compares the resulting bytes with the checked-in table. Omit `--check` to write the table. When
updating, record the new release, source digest and date, review the diff, then update the offline counts.

Manual titles and identifiers are distributed under the [PostgreSQL licence](COPYRIGHT).
