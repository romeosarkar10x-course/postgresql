# Who owns the next ticket?

Two tenants share the clerk login. A clerk sets a custom parameter, creates a temporary table, prepares a query and
takes a session advisory lock. Predict what another client sees after the first clerk finishes a request. Which client
can make a second request on the very same PostgreSQL backend?

## Prepare the offline lab

Use the [Node service prerequisites](service.md) and cache these Debian trixie amd64 packages from the repository root.
The hashes come from the trixie and trixie-security package indexes. To use an existing directory, export
`POOL_PACKAGES` with its path instead. The runner verifies the three snapshots each time, extracts them as postgres in
an executable 8 MiB tmpfs and starts PgBouncer on a private Unix socket. No package installation or host daemon is
needed. The trust login is for this disposable network-disabled container only.

```sh
mkdir -p .pgbouncer
(
    set -e
    cd .pgbouncer
    base=https://deb.debian.org/debian/pool/main
    curl -fsSLO "$base/p/pgbouncer/pgbouncer_1.24.1-1+deb13u3_amd64.deb"
    curl -fsSLO "$base/c/c-ares/libcares2_1.34.9-1~deb13u1_amd64.deb"
    curl -fsSLO "$base/libe/libevent/libevent-2.1-7t64_2.1.13-stable-1~deb13u1_amd64.deb"
    sha256sum -c ../fieldwork/pooling.sha256
)
```

## Repair the lookup

Write a SQL function `visible(wanted text) RETURNS TABLE(ticket int)` over
`tickets(owner text, ticket int PRIMARY KEY)`. Return every ticket of the requested owner exactly once. A missing or
NULL tenant must see nothing, including unowned rows. The caller binds an authenticated tenant for every request. The
setting `desk.tenant` may belong to someone else. Try your function before opening the example.

<details>
<summary>One solution</summary>

```sh
cat > harbour-pooling.sql << 'SQL'
CREATE FUNCTION visible(wanted text) RETURNS TABLE(ticket int)
LANGUAGE sql AS $$
    SELECT t.ticket FROM tickets t WHERE t.owner = wanted
$$;
SQL
./fieldwork/run.sh pooling 17.12 harbour harbour-pooling.sql
./fieldwork/run.sh pooling 18.7 harbour harbour-pooling.sql
```

</details>

## Check your predictions

Read the [configuration](pooling.sh) and [two-client experiment](pooling.cjs). Each alias has one backend slot.
PgBouncer 1.24.1 uses `server_reset_query = DISCARD ALL`, `server_reset_query_always = 0` and
`max_prepared_statements = 8`. Both PostgreSQL 17.12 and 18.7 gave these results.

| Route       | When client B runs           | Backend PID | Session state seen by B | Explicit transaction                |
| ----------- | ---------------------------- | ----------- | ----------------------- | ----------------------------------- |
| Direct      | A disconnected               | New         | Clean                   | COMMIT and ROLLBACK                 |
| Session     | A disconnected               | Same        | Reset                   | COMMIT and ROLLBACK                 |
| Transaction | A idle outside a transaction | Same        | Inherited               | COMMIT and ROLLBACK                 |
| Statement   | A idle after one statement   | Same        | Inherited               | BEGIN rejected, client disconnected |

- Trace the red setting, preserved temporary table, SQL `PREPARE fare` and lock through the handoff. In the last two
  rows B can read the temporary ticket and execute A's SQL statement. A separate observer cannot take the lock until
  disconnect or cleanup. With more slots a client might instead lose all four. Never rely on that accidental affinity.
- Both frontends name a protocol statement `lookup` with different SQL. Check 42, 43 and, for the two shared modes, 42
  again. This tests PgBouncer's enabled named-statement tracking separately from SQL PREPARE. The experiment makes no
  claim for disabled tracking, other reset settings or older poolers.
- After cleanup compare `SET LOCAL`, `ON COMMIT DROP` and a transaction advisory lock across several statements on one
  PID. Each disappears on either commit or rollback. The statement route rejects the opening BEGIN.
- B requests blue, red, NULL, an unknown owner and blue again while the setting says red. Even direct and session
  connections can carry stale state when an application reuses an open client. The test checks returned rows under a
  trusted caller. The clerk owns the table and could bypass the function with arbitrary SQL.

## Independent replay

Close the example. Run `./fieldwork/run.sh pooling 18.7 depot depot.sql` and repeat on 17.12. Record the PID pairs,
predict what fails if you read the session setting instead of the parameter and explain where to put a two-statement
transfer. Compare your results with the [checks](../tests/pooling.sh).
