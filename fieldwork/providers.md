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

## Designs only

These Linux methods need separate fixtures. The [18.7 validator](modules.md) tests tokens without a full OAuth issuer.
For each design use a private disposable system with no route to existing identity services, matching synthetic login
roles, and fresh client sessions.

| Method         | Platform and proposed positive and negative controls                                                                                                                                                                                                                                                                                                                               |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `gss` (GSSAPI) | Both builds have GSSAPI. Give a private Kerberos realm its own KDC, server keytab and principal map. Check a mapped ticket, then deny an unmapped principal. Stop the KDC and clear the synthetic ticket cache before retrying acquisition. Cached service tickets can survive an outage.                                                                                          |
| `oauth`        | Only [18.7](https://www.postgresql.org/docs/18/auth-oauth.html) has this method. Use a private HTTPS issuer, a configured validator from oauth_validator_libraries and a client built with OAuth support. Check a scoped token mapped to the role, then a wrong audience and an unavailable validation service if the validator uses one. No validator or issuer is supplied here. |

## Optional reading for other platforms

The labs target Linux only. SSPI requires a Windows server. A Windows domain can authenticate a user whose account still
lacks a PostgreSQL role mapping. BSD authentication requires an OpenBSD build with BSD Authentication support. A login
class selects an authentication style whose helper can fail even with the expected database role. Both topics remain in
each manual inventory as explained material. Neither requires a live exercise in this course.

## Independent variant

Close the walkthrough and repeat with the depot policy on both versions. For sorter, record which attempts reached the
account check and which failed despite having the correct password. From the transcript, classify each external failure
by layer. Explain which evidence rules out a bad local verifier and how you would distinguish a recovered directory from
a changed policy. Choose one design-only method and specify the build, isolation boundary, positive control and evidence
needed before claiming an outage test. Keep predictions, release, fixture name, command, client and server observations,
reasoning and cleanup in your own record. Rerun to reset. The scripted checks never write learner progress.
