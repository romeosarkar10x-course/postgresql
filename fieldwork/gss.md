# Who can reconnect during a Kerberos outage?

The harbour dispatcher accepts a mapped Kerberos identity. Predict the results for a second principal with valid
credentials, and for three clients during a Key Distribution Center (KDC) outage. One client has only a ticket-granting
ticket (TGT), one has a PostgreSQL service ticket and one has no tickets. Which attempts need the KDC?

## Prepare the private realm

Cache the [pinned PostgreSQL images](../manual/postgres-image.sh). From the repository root, download the
[Debian trixie amd64 packages](gss.sha256) for MIT Kerberos. Set `GSS_PACKAGES` to select another cache.

```sh
(
    set -eu
    mkdir -p "${GSS_PACKAGES:-.gss}"
    while read -r hash url; do
        file=${GSS_PACKAGES:-.gss}/${url##*/}
        curl -fsSL "$url" -o "$file"
        echo "$hash  $file" | sha256sum -c -
    done < fieldwork/gss.sha256
)
./fieldwork/run.sh gss 17.12 harbour
./fieldwork/run.sh gss 18.7 harbour
```

The [runner](gss.sh) extracts verified packages in a disposable Linux container as postgres. Only loopback exists. The
KDC listens on 127.0.0.1 port 1088. The client uses a fixed address and a synthetic hostname for the service principal.
DNS discovery is off. The realm database, random keys, keytabs, replay cache, client caches and PostgreSQL data live on
temporary storage and disappear with the container. No host Kerberos setup is needed. Never supply real credentials.
This shared account demonstrates the protocol only. In a deployment, protect the KDC and its keys separately from
clients and the database.

## Read the harbour transcript

1. The only TCP rule for the dispatcher role requires `gss include_realm=1 krb_realm=LEDGER.TEST map=crew`. The server
   keytab holds the key for `postgres/db.ledger.test@LEDGER.TEST`. The crew map in pg_ident.conf allows
   `pilot@LEDGER.TEST` to use dispatcher. Find `Online dispatcher|pilot@LEDGER.TEST|t|f`. The query reports current_user
   and the principal, gss_authenticated and encrypted columns from pg_stat_gssapi. The client requires GSS
   authentication and disables GSS transport encryption to isolate this exchange. Keep traffic inside the lab.
2. Find the PostgreSQL service ticket in the cache. A second client uses its own keytab and cache to request the same
   role as `driver@LEDGER.TEST`. Match the client failure to the server's `no match in usermap` message. How far did the
   driver get before the refusal?
3. The runner stops the KDC and waits for exit. In a copy saved just after kinit, find the TGT for
   `krbtgt/LEDGER.TEST@LEDGER.TEST`. The kvno request for a service ticket fails. Compare this with the `Cached` result
   from a fresh psql process using the pilot's original cache. Explain how the server keytab and still-valid service
   ticket permit the new connection.
4. The runner destroys that cache. The same pilot keytab now fails at kinit while getting initial credentials. Compare
   the two KDC errors to the mapping denial. A final local peer check confirms the database is still running.

## Independent variant

Close the walkthrough. Run `./fieldwork/run.sh gss 17.12 depot` and repeat with 18.7. The depot assigns the receiver
role to the driver. Predict which principal loses access and which clients can reconnect during the outage. Keep the
commands, releases, predictions, role and principal pairs, server denial, cache evidence and both failed requests.
Explain why a successful reconnect alone cannot demonstrate KDC recovery. Record container removal and rerun to reset.
The [scripted test](../tests/gss.sh) checks both variants, package corruption and cleanup. It records no learner pass.
