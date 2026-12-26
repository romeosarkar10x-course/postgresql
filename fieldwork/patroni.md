# Can the till find a writer?

East and west replicate asynchronously. Three etcd voters hold Patroni's leader key. Before each run predict which
server can accept the next sale, whether the client must retry and what will let the old writer return safely. Which
majority controls the lease? How many copies of a new sale does it guarantee?

## Prepare one disposable cluster per incident

Cache both PostgreSQL images as in the [backup rehearsal](operations.md#losing-the-order-server). From the repository
root, fetch the exact Debian trixie amd64 packages for Patroni 4.0.7, etcd 3.5.16 and the Python runtime. To reuse an
existing cache, export `PATRONI_PACKAGES` with its path. The [manifest](patroni.sha256) records the trixie main package
index hashes. If the mirror has retired a package, use a Debian snapshot with the same hash.

```sh
(
    set -e
    mkdir -p .patroni
    while read -r hash path; do
        file=.patroni/${path##*/}
        curl -fsSL "https://deb.debian.org/debian/$path" -o "$file"
        echo "$hash  $file" | sha256sum -c -
    done < fieldwork/patroni.sha256
)
```

The runner checks copied packages again, then unpacks them as postgres in 128 MiB of executable temporary storage.
Everything runs on private loopback in one network-disabled container with a 90-second deadline. Docker's init process
reaps orphaned processes after shutdown. Use the trust logins, HTTP endpoints and disposable passwords only here.

## Make the retry safe

Write `record_sale(k int, amount int) RETURNS boolean` for `sales(id int PRIMARY KEY, cents int NOT NULL)`. Insert once
and return true. Return false on replay without changing the original row. Use your trusted SQL for both pins.

```sh
for release in 17.12 18.7; do
    for event in leader minority quorum; do
        ./fieldwork/run.sh patroni "$release" "$event" retry.sql || exit 1
    done
done
```

<details>
<summary>Example retry</summary>

```sh
cat > retry.sql << 'SQL'
CREATE FUNCTION record_sale(k int, amount int) RETURNS boolean LANGUAGE sql AS $$
    WITH added AS (INSERT INTO sales VALUES (k,amount) ON CONFLICT DO NOTHING RETURNING id)
    SELECT EXISTS(SELECT FROM added)
$$;
SQL
```

</details>

## Read the incident log

The [client](patroni.py) queries etcd for the leader key with a linearizable read, falling back to other endpoints. It
sends a sale only when exactly one Patroni `/primary` check agrees with that key. A stale address or failure to read the
key closes the route. The direct SQL probes bypass that rule to test the database itself. The controller loop runs every
two seconds with a four-second retry timeout and a 20-second lease. Failsafe mode is disabled.

| Fault    | Prediction to check                         | Evidence to keep                                                                                                                                                                     |
| -------- | ------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Leader   | West can take over after the lease expires. | The supervisor kills east's Patroni process and immediately stops its postmaster. Check the failed direct probe before the first retry, then the writer on sale 2.                   |
| Minority | Two voters can renew east's lease.          | The first etcd endpoint dies. Watch the same route survive beyond the original lease and accept sale 2 while the voter is still down.                                                |
| Quorum   | One voter cannot authorize a writer.        | Two voters die. Check both databases for refusal or SQLSTATE 25006 after demotion. Keep the route closed for two client retries, restore the voters and identify the elected writer. |

For every run, match the final writer to the acknowledgement, a streaming follower rejecting writes and the same three
IDs and amounts on both copies. Sale 1 was already visible on west before the fault. Explain why asynchronous
replication could still lose a later acknowledgement. Sale 2 is submitted again under the same key. Why would treating a
conflict as success without checking the stored amount hide a client error?

## Compare with manual fencing

Run [the manual drill](fence.md) on the same release. Record `manual elapsed_ms` from cutting replication through the
first sale on the promoted server. Compare with `elapsed_ms` from fault injection to sale 2 here. Include the observed
retry count and explain the difference between repeated route lookups and replaying an acknowledged sale. The client
waits half a second between failed lookups and gives up after 55 seconds from injection. The minority and quorum
intervals include a deliberate observation period beyond the lease. Only the leader incident times an immediate client
attempt to fail over. The manual interval includes checking divergence and fencing a live server. These measurements
illustrate different procedures and do not predict production recovery times.

Manual promotion requires a positive stop before proceeding. In this leader incident the supervisor also prevents
automatic restart until after promotion, then lets Patroni manage recovery with rewind enabled. During quorum loss a
responsive Patroni can demote itself. Explain why a stalled controller and a writable postmaster still need an
independent watchdog or power fence. One container cannot reproduce independent power domains.

Keep the prediction, SQL, release, commands, timings, direct probes and both ledger checks. The runner removes each
cluster on exit. For a fresh attempt, hide the table, swap the order of incidents and explain which logs would make you
refuse to reopen the till.
