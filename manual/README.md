# PostgreSQL manual inventory

Recorded on **2026-12-25** for the installed releases. The [coverage roadmap](../TODO.md) tracks work on these manuals.
Counts measure inventory size. Full syntax, platform restrictions and evidence of mastery still need review.

## Structure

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

## Objects and documented forms

The **2026-12-25** snapshots join each object to a structural ID in the same release via `parent`. Resolve `source` as
above. Sort and diff by `id`, including punctuation, case and spaces in SQL signatures. Rows can overlap. For example, a
documented polymorphic form can describe several catalog overloads.

| Snapshot                   | Functions | Operators | Casts | Types | Settings | Tables | Views | Modules | Forms | Total rows |
| -------------------------- | --------: | --------: | ----: | ----: | -------: | -----: | ----: | ------: | ----: | ---------: |
| [17.12](17.12.objects.tsv) |     3,320 |       799 |   229 |   107 |      419 |     68 |   143 |      52 | 1,537 |      6,834 |
| [18.7](18.7.objects.tsv)   |     3,403 |       799 |   235 |   107 |      444 |     68 |   145 |      54 | 1,563 |      6,978 |

Each total also includes 43 type spellings with aliases, 37 programs, 52 wire messages, eight streaming messages, 19
logical replication messages and the shared TupleData payload. Message details use F for frontend and B for backend.
Modules include the SPI examples. Bundled module availability can depend on build options.

- `form` retains distinct DocBook signatures from function tables, SQL function synopses and bundled module
  declarations. Brackets mark optional arguments. The last ID component is the first 16 hexadecimal digits of the
  normalized UTF-8 signature's SHA-256. Review changed spellings as removals and additions.
- The pristine cluster supplies `pg_catalog` routines (including internal functions and aggregates), operators, explicit
  `pg_cast` rows, types except generated array and relation row types, and settings. Tables and views include
  `information_schema`. No extra extensions are installed. The manual supplements settings with documented module
  options and entries unavailable in the image (`manual only`). Image-specific settings can also appear.
- `detail` gives the result type, internal type name, schema, setting type or cast context/method. See
  [pg_cast](https://www.postgresql.org/docs/18/catalog-pg-cast.html) for the codes and coercions omitted from that
  catalog. For example, `i/f` means implicit conversion using a function.
- Function and operator links use signature text and family matches. Ambiguous or internal objects can point to the
  catalog definition. Those pages explain how to identify the object. The exact overload and cast lists come from
  [catalog.sh](catalog.sh). Coverage of syntax described only in prose and extension-specific overloads needs review.

## Reproduce and check

Run `python3 -B -m unittest discover manual` from the repository root for offline checks of both tables.

For structural verification, use Python 3.9+, curl, GNU Make, a C compiler, Bison, Flex, Perl, tar with bzip2,
sha256sum, xmllint, xsltproc, DocBook XML 4.5 and the DocBook XSL stylesheets with local XML catalogs. The
[checksums](SHA256SUMS) come from the archives' adjacent `.sha256` files. Build in a fresh directory to avoid stale
pages. No PostgreSQL server or database is required.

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

To verify the object tables, keep the built sources above and use Docker with the Linux amd64 image digests in
[catalog.sh](catalog.sh) available locally. The script runs a new cluster in a disposable container with no network or
host mounts. The generator checks both the XML version and `server_version_num`. Keep the raw catalog outside the
repository. Omit `--check` to regenerate after updating the structural tables.

```sh
for version in 17.12 18.7; do
    sh "$manual/catalog.sh" "$version" > "$work/$version.catalog.tsv"
    python3 "$manual/objects.py" "$version" "$work/postgresql-$version/doc/src/sgml" "$work/$version.catalog.tsv" --check
done
```

Manual titles, signatures and identifiers are distributed under the [PostgreSQL licence](COPYRIGHT).
