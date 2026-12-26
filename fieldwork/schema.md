# Rebuild a shipping manifest

A clerk can read shipment IDs. Can that clerk recover the structure of the shipping database? Predict the tables,
columns and constraints reported by the three information schema queries in the [runner](schema.sh) as curator and
clerk. Compare with pg_class and pg_attribute. Predict the result of reading units as clerk.

The curator owns schema `manifest`. Table `dock` has an integer primary key id and a unique, required varchar(12) label.
Table `load` has an integer primary key id, a dropped text column, a required integer dock_id referencing dock(id) and
nullable numeric(6,2) units with default 1.25 and a positive-value check. The clerk has schema USAGE and SELECT on
load(id) alone. Both roles receive their own empty `rebuilt` schema in turn.

## Harbour walkthrough

Write a psql script that works as either login. Create `rebuilt.visible` with table_name, column_name and
ordinal_position from information_schema.columns for manifest. Reconstruct both empty tables in rebuilt, preserving
logical column order, names, types, defaults, nullability and named primary, unique, check and foreign key constraints.
Redirect the foreign key to the new dock. Ignore ownership, privileges, physical gaps and names of NOT NULL constraints.

Cache the pinned images once. Use trusted scripts only. The runner uses a fresh offline cluster for each invocation.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-schema.sql << 'SQL'
CREATE VIEW rebuilt.visible AS
SELECT table_name, column_name, ordinal_position
FROM information_schema.columns WHERE table_schema='manifest';

SET search_path=pg_catalog;
SELECT format('CREATE TABLE rebuilt.%I (%s)', c.relname,
    string_agg(format('%I %s%s%s', coalesce(i.column_name,a.attname), format_type(a.atttypid,a.atttypmod),
        CASE WHEN a.attnotnull THEN ' NOT NULL' ELSE '' END,
        coalesce(' DEFAULT '||pg_get_expr(d.adbin,d.adrelid),'')
    ), ', ' ORDER BY a.attnum))
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
JOIN pg_attribute a ON a.attrelid=c.oid
LEFT JOIN information_schema.columns i ON i.table_schema=n.nspname
    AND i.table_name=c.relname AND i.ordinal_position=a.attnum
LEFT JOIN pg_attrdef d ON (d.adrelid,d.adnum)=(c.oid,a.attnum)
WHERE n.nspname='manifest' AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped
GROUP BY c.oid
\gexec

SELECT format('ALTER TABLE rebuilt.%I ADD CONSTRAINT %I %s', c.relname, k.conname,
    replace(pg_get_constraintdef(k.oid),'REFERENCES manifest.', 'REFERENCES rebuilt.'))
FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid
WHERE c.relnamespace='manifest'::regnamespace AND k.contype IN ('p','u','c','f')
ORDER BY k.contype='f'
\gexec
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh schema "$pin" harbour harbour-schema.sql
done
```

## Read the evidence

Expect these lines on both releases.

```text
curator tables dock,load
curator columns dock.id:1,dock.label:2,load.id:1,load.dock_id:3,load.units:4
curator keys CHECK,FOREIGN KEY,PRIMARY KEY,PRIMARY KEY,UNIQUE
readable 2
rejected hidden 42501
clerk tables load
clerk columns load.id:1
clerk keys none
clerk catalog dock.id:1,dock.label:2,load.id:1,load.dock_id:3,load.units:4
```

The owner sees both tables and all live fields. A column grant makes load visible in tables, but columns exposes only
the granted field. table_constraints requires ownership or a privilege beyond SELECT. The probe keeps only the named
units check among CHECK rows so NOT NULL reporting does not affect the comparison. Both roles can inspect the catalog
rows here. Knowing the name and type of units confers no right to read its value.

The first query records the accessible subset. Join those names by schema, table and ordinal position. Fall back to the
catalog name where a privilege filter removes the row. Attribute numbers skip position 2 on load. Filter system and
dropped fields, then order by number. Join defaults on both relation and attribute number. The type modifier preserves
widths and scale. On 18, NOT NULL can also appear in pg_constraint. Use attnotnull once on both releases.

Each `\gexec` executes the SQL rows returned by the preceding query. Build all keys before adding foreign keys. The
restricted search path forces schema qualification for the referenced table. The text replacement is specific to these
trusted fixtures. It cannot safely rewrite arbitrary expressions or quoted names.

The runner grants the clerk SELECT on units and expects the view to expand to `id,units`. It compares the reconstructed
definitions, then inserts dock 9 only in the copy. A load there gets 1.25 units. Dock 1 exists only in the original and
fails in the copy with 23503. Zero units fail with 23514 and a repeated dock label with 23505.

## Depot practice

Close the example. Write `depot-schema.sql` for the same contract with an extra required mixed-case column containing a
space, a text default and a composite unique constraint. Predict which reports change. Try omitting defaults and explain
which lines of the comparison reveal the error.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh schema "$pin" depot depot-schema.sql
done
```

Save predictions, SQL, version, role inventories, reconstructed definitions, SQLSTATEs and cleanup evidence. Explain why
the clerk's report alone cannot establish that a table or a key is absent.
