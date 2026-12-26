# Which labels will collide?

A directory is moving from libc C byte order to German ICU sorting. It will ignore case, respect accents and keep a
unique index. Find every group of conflicting labels before changing the column. Preserve the original spelling so a
reviewer can decide which records to rename.

## Predict first

The lab creates two collations in a UTF8 database.

```sql
CREATE COLLATION byte_order (provider = libc, locale = 'C');

CREATE COLLATION directory (
    provider = icu,
    locale = 'de-u-ks-level2',
    deterministic = false
);
```

Write down the expected order of Apfel, Zug and Öl under each collation. Which pairs compare equal among Öl, öl and Ol?
Predict the results or SQLSTATEs of these statements on 17.12 and 18.7. Run them separately if using your own scratch
database.

```sql
SELECT length('é'), length(U&'e\0301'), U&'e\0301' IS NFC NORMALIZED;
SELECT normalize('①', NFC), normalize('①', NFKC);
SELECT lower('Straße' COLLATE directory);
SELECT casefold('Straße' COLLATE directory), casefold('Straße' COLLATE byte_order);
SELECT collname, collprovider, collisdeterministic, collversion, pg_collation_actual_version(oid)
FROM pg_collation WHERE collnamespace='public'::regnamespace;
```

A LATIN1 client sends the bytes `63 61 66 e9`. Predict the stored UTF8 bytes and the bytes returned to that client. What
happens if the client declares UTF8 for those same bytes? Can a LATIN1 client receive a euro sign?

The directory also imports local arrival times. Predict how one stored `timestamptz` at noon UTC on 1 July 2024 will
display in UTC, America/New_York and Asia/Kolkata. Predict the result type at each step below and the SQLSTATE if you
replace the first zone with `Invalid/Zone`.

```sql
SET
    TIME ZONE 'UTC';

SELECT
    timestamp '2024-07-01 08:00' AT TIME ZONE 'America/New_York' AS instant;

SELECT
    timestamptz '2024-07-01 12:00+00' AT TIME ZONE 'Asia/Kolkata' AS local_arrival;
```

Now try New York arrivals at `2024-11-03 01:30` and `2024-03-10 02:30`. For each, predict the UTC instant chosen by
`AT TIME ZONE 'America/New_York'` and by explicit `-04` and `-05` offsets on a `timestamptz` literal. Which choices give
back the original wall time when converted to New York again?

## Harbour walkthrough

The runner supplies `incoming(id integer PRIMARY KEY, label text COLLATE byte_order)` with `(1,'Öl')`, `(2,'Zug')`,
`(3,'öl')` and `(4,NULL)`. Submit a view called `collisions` with one column, `ids integer[]`. For each group that would
violate an ordinary unique constraint under `directory`, return all its IDs in ascending order. Exclude NULL labels.
Empty strings count as values.

From the repository root, cache both images. Use only trusted scripts. They run as owner in a disposable cluster with
networking disabled.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-locale.sql << 'SQL'
CREATE VIEW collisions AS
SELECT array_agg(id ORDER BY id) AS ids
FROM incoming
WHERE label IS NOT NULL
GROUP BY label COLLATE directory
HAVING count(*) > 1;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh locale "$pin" harbour harbour-locale.sql
done
```

Expect `{1,3}`. GROUP BY uses the target comparison while the array keeps the IDs of both original rows. Ordinary UNIQUE
allows multiple NULLs, but GROUP BY would collect them together. The runner changes the rows and reads your view again
before removing the container.

## Read the evidence

- [Normalization and folding](locale/functions-string.case) show that precomposed é has one code point and the
  decomposed spelling has two. C distinguishes their bytes. NFC composes the pair, NFD decomposes it and NFKC also turns
  ① into 1. Lowercasing Straße gives straße. On 17.12, casefold is absent (`42883`). On 18.7, ICU folding gives strasse
  while libc C gives straße. Folding can change length. Use the target comparison itself to predict uniqueness.
- [Client conversion](locale/multibyte-automatic-conversion.case) sets PGCLIENTENCODING on separate psql connections.
  UTF8 storage ends in `c3 a9` and the LATIN1 result ends in `e9`. The same input declared as UTF8 fails with `22021`.
  Returning the euro sign to LATIN1 fails with `22P05`. Only the original row survives.
- [Comparison](locale/collation-nondeterministic.case) puts Zug before Öl under C and after it under German ICU.
  Secondary strength retains accents and ignores case here. Disabling the byte tie-break lets Öl and öl compare equal,
  as do the two canonical spellings of é. Ol stays distinct.
- [Versions](locale/catalog-pg-collation.case) prints the provider, deterministic flag, recorded version and current
  provider version. The two ICU versions agree. C reports two NULLs because there is no version to compare. After a
  provider upgrade, investigate mismatches, check for new collisions and rebuild affected indexes before refreshing the
  recorded version. REFRESH VERSION only updates metadata.

## Check the arrival clock

[Session rendering](locale/datatype-timezones.case) reads one stored instant three times. The UTC display is 12:00+00,
New York shows 08:00-04 and Kolkata shows 17:30+05:30. The session zone controls display. A `timestamptz` stores the
instant and loses the input zone name. Keep the name separately when future scheduling needs local rules.

[AT TIME ZONE](locale/functions-datetime-zoneconvert.case) interprets the first wall time in New York, returning
`timestamp with time zone` at 12:00 UTC. Applied to that instant, it returns Kolkata's 17:30 as a
`timestamp without time zone`. An unknown zone raises `22023`.

The [transition check](locale/datetime-invalid-input.case) compares both offsets with PostgreSQL's choice. Read each
pair as UTC time followed by the New York clock on the same date.

| New York input   | Named zone    | Explicit -04  | Explicit -05  |
| ---------------- | ------------- | ------------- | ------------- |
| 2024-11-03 01:30 | 06:30 → 01:30 | 05:30 → 01:30 | 06:30 → 01:30 |
| 2024-03-10 02:30 | 07:30 → 03:30 | 06:30 → 01:30 | 07:30 → 03:30 |

In November the clock moves back. Both instants round-trip and PostgreSQL uses the offset after the change by default.
Ask which occurrence the sender intended. In March the clock jumps forward. PostgreSQL applies the offset before the
change and the result displays an hour later. Neither offset recovers 02:30. Flag the mismatch for correction if the
import must preserve local times. Both defaults happen to be -05 here.

## Follow the migration

The [index case](locale/indexes-collations.case) uses a separate table, `places`, with the harbour labels and Apfel in
place of NULL. It already has a unique constraint. Predict the outcome of the first statement and explain why the second
attempt can succeed.

```sql
ALTER TABLE places
ALTER COLUMN label TYPE text COLLATE directory;

BEGIN;

UPDATE places
SET
    label = 'Öl 2'
WHERE
    id = 3;

ALTER TABLE places
ALTER COLUMN label TYPE text COLLATE directory;

COMMIT;
```

The first attempt fails with `23505`. The column and index still use byte_order. The exercise assumes the owner approved
renaming ID 3. After the retry, both catalog entries use directory and the unique index is valid. The runner discourages
sequential scans for this tiny table and checks that EXPLAIN ANALYZE actually scanned the index in order without a
separate sort. Expect IDs 4, 1, 3, 2. Inserting öl again fails with `23505` and looking it up finds ID 1. This change
uses the installed libraries throughout.

## Depot practice

Close the walkthrough and write `depot-locale.sql` to the same contract. Predict how repeats, NULLs, accented letters,
decomposed marks and empty labels affect groups. Try grouping under the original collation and explain the missing IDs.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh locale "$pin" depot depot-locale.sql
done
```

Save your predictions, commands, release, site, SQL, returned bytes, versions, SQLSTATEs, index plan, both view results,
arrival round trips and cleanup evidence. Explain which data changes require an owner's decision before retrying the
migration.
