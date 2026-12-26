# Diagnose a provider failure

Run the [local authentication exercise](operations.md#authenticate-local-clients) on 17.12 and 18.7. Each successful
submission continues into this fixed experiment in the same disposable container. The runner replaces the submitted
policy. Only the administrative socket and TLS connections to the selected database from 127.0.0.1 can succeed. The
[fixture](provider.pl) uses Perl from the pinned images. It binds only to container loopback. The container has no
external network. All roles, keys, passwords and the RADIUS secret are disposable. Never supply a real identity or
provider address. The LDAP simple bind itself is unencrypted inside this isolated fixture. PostgreSQL client TLS
protects a different connection.

Before running, predict which requests reach a provider and whether a later matching SCRAM rule can rescue a failed
login. The roles directory, remoteid, dialin and the PAM user each have valid SCRAM credentials. Each has a more
specific provider rule first. For directory, predict the client result for a correct password, a wrong one and the
correct one again after the provider stops.

## What runs on both releases

The [runner](authentication.sh) opens fresh psql connections and checks the authenticated role, address and TLS state.
Every expected connection failure must exit 2 with the requested diagnostic. A `Confirmed` line reports a server log
match. These are the Chapter 20 methods in the [17.12](../manual/17.12.tsv) and [18.7](../manual/18.7.tsv) inventories.
See also the [17](https://www.postgresql.org/docs/17/auth-methods.html) and
[18](https://www.postgresql.org/docs/18/auth-methods.html) method summaries.

| Method                             | Identity source and observation                                                                                                                                                                                                                                                                                                                                      |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `peer` and `reject`                | The Linux kernel supplies the socket identity for peer mapping. Explicit reject refuses the connection without consulting a provider. Both run in the submitted policy.                                                                                                                                                                                              |
| `cert`                             | A temporary CA signs client and server certificates. Compare wrong subject, rotated trust and successful reconnect in the first phase. No live CA service participates.                                                                                                                                                                                              |
| `trust`                            | The assumed role succeeds with libpq requiring no authentication challenge. Anyone reaching this rule could claim that role. TLS alone here checks the server.                                                                                                                                                                                                       |
| `password`, `md5`, `scram-sha-256` | PostgreSQL checks local verifiers. The direct role sends a clear password inside TLS. The legacy role uses an MD5 verifier solely to demonstrate the deprecated exchange. Both fail with a wrong password. An md5 rule with a SCRAM verifier would switch to SCRAM. The client requires the intended exchange via PGREQUIREAUTH. Prefer SCRAM as in the first phase. |
| `pam`                              | A dedicated Linux PAM service checks a synthetic password and account in two phases. Trace the three failures below.                                                                                                                                                                                                                                                 |
| `ldap`                             | A one-use simple-bind fixture on TCP 1389 checks the two expected binds for uid=directory. LDAP result 0 admits the first login. Result 49 rejects the wrong password. The listener then closes.                                                                                                                                                                     |
| `ident`                            | For remoteid, PostgreSQL queries the TCP client's Ident service on loopback port 113. No listener exists. Check the server connection failure. On a Unix socket this method would instead use peer.                                                                                                                                                                  |
| `radius`                           | A UDP sink on port 18120 observes an Access-Request for the dialin test and withholds the reply. PostgreSQL reports a timeout. No Access-Accept or Access-Reject exchange is simulated.                                                                                                                                                                              |

For example, both failed directory logins report `LDAP authentication failed`. The first has `Invalid credentials` in
the server log. The second has `Can't contact LDAP server` even with the original password. Neither reaches SCRAM. The
runner then removes just the four provider rules and restarts the disposable copy. The same four roles succeed with
SCRAM required. This isolates first-match behavior. It does not demonstrate provider recovery or a production failover
policy.

## Trace a PAM login

The harbour login is porter. Before starting, predict which PAM calls will run with a wrong password, a disabled account
or a missing password file. PostgreSQL already has a LOGIN role for porter. The first matching rule uses
`pam pamservice=ledger-pam`. The runner mounts [that service](ledger-pam) read-only inside the offline container. Both
lines use Linux `pam_exec.so` to call a [synthetic helper](pam.pl) as postgres. Only the authentication line passes the
supplied password on standard input. The account line checks an active flag. The password file, flag and event log live
in private container memory. Never install this teaching service on the host.

Read the `PAM` lines after each connection. Match them to the PostgreSQL server diagnostics and the client result.

1. With the correct password and an active account, expect `auth allowed` then `account allowed`. Verify the role,
   loopback address and TLS flag in the query result.
2. A wrong password produces `auth denied` and `pam_authenticate failed`. No account check runs.
3. The runner removes the active flag and sends the correct password. Expect `auth allowed`, `account denied` and
   `pam_acct_mgmt failed`.
4. The runner restores the flag and moves the password file away. The helper records `auth unavailable`. The client gets
   the same `PAM authentication failed` as in the two denials. Explain why the client alone cannot locate the fault.
5. The store stays offline for the final SCRAM control. Compare the two successful porter sessions and explain which
   change made the second one possible.

## Trace GSSAPI tickets

Run the [Kerberos exercise](gss.md) separately on both releases. Compare a denied role mapping with a KDC outage, then
test reconnects with different cached tickets.

## Trace an OAuth grant

On 18.7, predict which fresh sessions can start when a client still holds a valid grant but the issuer has stopped. Then
predict what changes if the validator loses its copy of the grant. This exercise uses the
[OAuth method](https://www.postgresql.org/docs/18/auth-oauth.html) and a real HTTPS token request. Compare the
[server module lab](modules.md), where the client supplies fixed strings.

Use the [PGXS prerequisites](pgxs.md#build-and-run), Node 26 for Linux amd64 and the repository dependencies installed
with `pnpm install --frozen-lockfile`. The builder stages both debug servers and builds the OAuth binaries only on 18.7.
Run from the repository root. Omit the archive directory if both builds are cached.

```sh
sh fieldwork/build-pgxs.sh /path/to/archives
./fieldwork/run.sh oauth 18.7 harbour
```

The [runner](oauth.sh) checks the release and uses the private socket of an ephemeral cluster. Docker disables external
networking. The [issuer and client](oauth.cjs) share a Node process on container loopback. The client trusts a newly
generated certificate for 127.0.0.1, authenticates with a temporary secret and requests a client credentials grant at
`https://127.0.0.1:8443/token`. This is a machine identity. There is no browser or device flow. The fixture uses an
audience parameter and stores just the latest opaque token with its claims in a private file. A new grant replaces the
previous one. Keys, grants and the cluster disappear with the container. Never run these helpers on a live cluster or
supply a real identity, secret or provider.

1. Check that a bad client credential gets HTTP 401 before any database login. Then trace a successful request for the
   postgres audience with dispatch scope. The client pipes the bearer to a fresh [libpq process](oauth/issuer_login.c)
   through standard input. Its hook supplies the token and `require_auth=oauth` requires the OAuth exchange.
2. Find the issuer, scope and crew map on the OAuth rule. The [validator](oauth/lab_issuer.c) in
   `oauth_validator_libraries` checks the registry entry, issuer, expiry, audience and scope. PostgreSQL maps pilot to
   courier. Match `Connected courier|oauth:pilot` to current_user and system_user in the client query.
3. Compare the next two issued grants. One targets reports, the other permits audit. Both cause the same client
   authentication failure. The runner checks the new server log lines for each attempt before reporting which claim
   failed. Explain why issuing a token alone cannot guarantee access.
4. After a new successful grant, the issuer closes its socket. Check ECONNREFUSED on the next HTTPS request, then
   compare the fresh database login with the cached token. It expires after 120 seconds. The server uses local state and
   needs no HTTPS call to validate it.
5. The runner moves the registry away and tries the same token again. Match the refusal to `registry unavailable`. It
   restores the file and repeats the login with the issuer still down. What does this control rule out?

Close the walkthrough and run `./fieldwork/run.sh oauth 18.7 depot` independently. Predict the mapping for driver, the
required unload scope and the effect of each outage. Record the release, command, predictions, issued claims, role and
authenticated identity, rejection reasons, recovery evidence and cleanup. Keep bearer values out of your notes. Check
both transcripts and container removal with `sh tests/oauth.sh`.

## Optional reading for other platforms

The labs target Linux only. SSPI requires a Windows server. A Windows domain can authenticate a user whose account still
lacks a PostgreSQL role mapping. BSD authentication requires an OpenBSD build with BSD Authentication support. A login
class selects an authentication style whose helper can fail even with the expected database role. Both topics remain in
each manual inventory as explained material. Neither requires a live exercise in this course.

## Independent variant

Close the walkthrough and repeat with the depot policy on both versions. For sorter, record which attempts reached the
account check and which failed despite having the correct password. From the transcript, classify each external failure
by layer. Explain which evidence rules out a bad local verifier and how you would distinguish a recovered directory from
a changed policy. Keep predictions, release, fixture name, command, client and server observations, reasoning and
cleanup in your own record. Rerun to reset. The scripted checks never write learner progress.
