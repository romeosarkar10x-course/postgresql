# PostgreSQL manual inventory

Recorded on **2026-12-25** for the installed releases. The [coverage roadmap](../TODO.md) tracks work on these manuals.
Counts measure inventory size. Full syntax, platform restrictions and evidence of mastery still need review. See the
[coverage ledger](LEDGER.md) for independent passes and release comparisons.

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
| [17.12](17.12.objects.tsv) |     4,425 |     1,126 |   260 |   107 |      419 |     68 |   143 |      52 | 1,537 |      8,297 |
| [18.7](18.7.objects.tsv)   |     4,539 |     1,126 |   266 |   107 |      444 |     68 |   145 |      54 | 1,563 |      8,472 |

Each total also includes 43 type spellings with aliases, 37 programs, 52 wire messages, eight streaming messages, 19
logical replication messages and the shared TupleData payload. Message details use F for frontend and B for backend.
Modules include the SPI examples. Bundled module availability can depend on build options.

- `form` retains distinct DocBook signatures from function tables, SQL function synopses and bundled module
  declarations. Brackets mark optional arguments. The last ID component is the first 16 hexadecimal digits of the
  normalized UTF-8 signature's SHA-256. Review changed spellings as removals and additions.
- The pristine cluster supplies `pg_catalog` routines (including internal functions and aggregates), operators, explicit
  `pg_cast` rows, types except generated array and relation row types, and settings. Tables and views include
  `information_schema`. The script reads these rows before installing any extensions. The manual supplements settings
  with documented module options and entries unavailable in the image (`manual only`). Image-specific settings can also
  appear.
- `detail` gives the result type, internal type name, schema, setting type or cast context/method. See
  [pg_cast](https://www.postgresql.org/docs/18/catalog-pg-cast.html) for the codes and coercions omitted from that
  catalog. For example, `i/f` means implicit conversion using a function.
- Function and operator links use signature text and family matches. Ambiguous or internal objects can point to the
  catalog definition. Those pages explain how to identify the object. The exact overload and cast lists come from
  [catalog.sh](catalog.sh). Syntax described only in prose still needs review.

### Bundled extensions

The totals above include the following Appendix F objects from the pinned images.

| Release | Installed extensions | Functions | Operators | Casts |
| ------- | -------------------: | --------: | --------: | ----: |
| 17.12   |                   44 |     1,105 |       327 |    31 |
| 18.7    |                   45 |     1,136 |       327 |    31 |

After the pristine queries, the script installs each available extension at its default version in a transaction,
excluding the preinstalled PL/pgSQL language. It reads direct extension membership from `pg_depend` for `pg_proc`,
`pg_operator` and `pg_cast`, then rolls back. This includes support routines and overloads without individual manual
entries. Installation does not test runtime requirements such as preloading a library.

An installed `module/<name>` records its extension version in `detail`. A blank value means the module was not installed
as an extension in this image. Each member uses `<kind>/extension/<name>/<signature>`, for example
`function/extension/pgcrypto/digest(bytea,text)`. The member shares its module's structural parent and source, including
SPI section anchors. These links identify the owning module. The catalog supplies the exact signature and result or cast
codes. Each member counts separately in the ledger, even when a single documented form covers several overloads.

## Syntax variants and platform notes

The **2026-12-25** snapshots use the rendered HTML to preserve optional arguments, alternatives and cross-reference
text. Join `parent` to the structural inventory and resolve `source` against the same release. A link can point directly
to a named option within the section.

| Snapshot                    | Synopses | Reference terms | Alternative passages | Platform passages |
| --------------------------- | -------: | --------------: | -------------------: | ----------------: |
| [17.12](17.12.variants.tsv) |    1,193 |           2,438 |                1,591 |               926 |
| [18.7](18.7.variants.tsv)   |    1,198 |           2,501 |                1,640 |               910 |

- `synopsis` covers every HTML synopsis block, including all 237 SQL, ECPG and program reference pages. Repeated
  unindented opening keywords and shared `where` definitions can start separate rows. Read rows for the same parent
  together. For example, the `ALTER TABLE` actions apply to the form using `action`. A ↵ marks a nonempty line break.
  Brackets and alternatives stay together. Counts do not enumerate possible argument combinations.
- `term` records reference-page definition list headings. A vertical bar separates spellings grouped in the same
  heading. Search for `--echo-all` to find the short form and option link.
- `alternative` and `platform` are review candidates from paragraphs throughout the manual. The [patterns](variants.py)
  look for phrases such as “alternative spelling”, operating systems and build requirements. Check the source for
  surrounding qualifications. A paragraph ending in a colon can include its following example. `context` keeps the
  enclosing term or synopsis qualifier, such as the Windows restriction on `pg_ctl register`.
- `alternative` also includes optional or ignored key words, noise words and equivalent spellings. For example,
  `CREATE TRIGGER` accepts both `FUNCTION` and `PROCEDURE`, with a deprecation warning in the manual for the latter.
  When “or equivalently” or “can equivalently be written as” joins two code blocks, `context` holds the first example
  and `text` includes the second.
- `platform` also includes multiword paragraphs under recognized system names in definition lists and plain table cells
  matching both platform and qualification patterns. For example, the macOS term identifies the system for the SHMMAX
  limit. In 18.7 the preceding cells `closed | boolean` identify the field affected by a platform restriction in
  `postgres_fdw`. Patterns can match unrelated comparisons and miss restrictions in other wording, examples, headings or
  tables.

Rows sort by `id`, formed from the kind, structural parent and first 16 hex digits of the SHA-256 of the UTF-8
`context`, one tab and `text`. Repeated identical rows collapse. Compare keys across releases and review wording and
numbering changes as additions and removals. Anchor changes alone leave the key intact.

## Reproduce and check

Run `python3 -B -m unittest discover manual` from the repository root for offline checks of the inventories.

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
        python3 -B "$manual/variants.py" "$version" doc/src/sgml --check
    )
done
```

The generator matches DocBook sections to rendered HTML in order, checks named anchors and page coverage, rejects
duplicate IDs and compares the resulting bytes with the checked-in table. Omit `--check` to write the table. When
updating, record the new release, source digest and date, review the diff, then update the offline counts.

To verify the object tables, keep the built sources above and use Docker with the Linux amd64 image digests in
[postgres-image.sh](postgres-image.sh) available locally. The catalog script runs a new cluster in a disposable
read-only container with no network or host mounts, a 256 MiB temporary filesystem, 512 MiB of memory, one CPU, 64
processes and a 90-second timeout. The generator checks both the XML version and `server_version_num`. Keep the raw
catalog outside the repository. Omit `--check` to regenerate after updating the structural tables.

```sh
for version in 17.12 18.7; do
    sh "$manual/catalog.sh" "$version" > "$work/$version.catalog.tsv"
    python3 "$manual/objects.py" "$version" "$work/postgresql-$version/doc/src/sgml" "$work/$version.catalog.tsv" --check
done
```

Manual excerpts, titles, signatures and identifiers are distributed under the [PostgreSQL licence](COPYRIGHT).
