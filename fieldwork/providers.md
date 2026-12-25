# Diagnose a provider failure

Run the [local authentication exercise](operations.md#authenticate-local-clients) on 17.12 and 18.7. Each successful
submission continues into this fixed experiment in the same disposable container. The runner replaces the submitted
policy. Only the administrative socket and TLS connections to the selected database from 127.0.0.1 can succeed. The
[fixture](provider.pl) uses Perl from the pinned images. It binds only to container loopback. The container has no
external network. All roles, keys, passwords and the RADIUS secret are disposable. Never supply a real identity or
provider address. The LDAP simple bind itself is unencrypted inside this isolated fixture. PostgreSQL client TLS
protects a different connection.

Before running, predict which requests reach a provider and whether a later matching SCRAM rule can rescue a failed
login. The roles directory, remoteid and dialin each have valid SCRAM credentials. Each has a more specific provider
rule first. For directory, predict the client result for a correct password, a wrong one and the correct one again after
the provider stops.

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
| `ldap`                             | A one-use simple-bind fixture on TCP 1389 checks the two expected binds for uid=directory. LDAP result 0 admits the first login. Result 49 rejects the wrong password. The listener then closes.                                                                                                                                                                     |
| `ident`                            | For remoteid, PostgreSQL queries the TCP client's Ident service on loopback port 113. No listener exists. Check the server connection failure. On a Unix socket this method would instead use peer.                                                                                                                                                                  |
| `radius`                           | A UDP sink on port 18120 observes an Access-Request for the dialin test and withholds the reply. PostgreSQL reports a timeout. No Access-Accept or Access-Reject exchange is simulated.                                                                                                                                                                              |

For example, both failed directory logins report `LDAP authentication failed`. The first has `Invalid credentials` in
the server log. The second has `Can't contact LDAP server` even with the original password. Neither reaches SCRAM. The
runner then removes just the three provider rules and restarts the disposable copy. The same three roles succeed with
SCRAM required. This isolates first-match behavior. It does not demonstrate provider recovery or a production failover
policy.

## Designs only

These methods require separate fixtures. No attempt contacts them. For each design use a private disposable system with
no route to existing identity services, matching synthetic login roles, and fresh client sessions.

| Method         | Platform and proposed positive and negative controls                                                                                                                                                                                                                                                                                                                               |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `gss` (GSSAPI) | Both builds have GSSAPI. Give a private Kerberos realm its own KDC, server keytab and principal map. Check a mapped ticket, then deny an unmapped principal. Stop the KDC and clear the synthetic ticket cache before retrying acquisition. Cached service tickets can survive an outage.                                                                                          |
| `sspi`         | Requires a Windows server. Use an isolated Windows test domain, a mapped disposable account and a second unmapped account. Compare successful integrated login with denied mapping. Neither Linux image can serve SSPI.                                                                                                                                                            |
| `pam`          | Both builds support PAM. Use an image with a dedicated test service and synthetic authentication and account modules. Permit one fixture user, then deny the account phase. Never invoke host PAM or an unspecified default stack.                                                                                                                                                 |
| `bsd`          | Requires OpenBSD and a build with BSD Authentication. In a throwaway VM use a private login class and test authentication style. Compare success with a forced helper failure.                                                                                                                                                                                                     |
| `oauth`        | Only [18.7](https://www.postgresql.org/docs/18/auth-oauth.html) has this method. Use a private HTTPS issuer, a configured validator from oauth_validator_libraries and a client built with OAuth support. Check a scoped token mapped to the role, then a wrong audience and an unavailable validation service if the validator uses one. No validator or issuer is supplied here. |

## Independent variant

Close the walkthrough and repeat with the depot policy on both versions. From the transcript, classify each external
failure by layer. Explain which evidence rules out a bad local verifier and how you would distinguish a recovered
directory from a changed policy. Choose one design-only method and specify the build, isolation boundary, positive
control and evidence needed before claiming an outage test. Keep predictions, release, fixture name, command, client and
server observations, reasoning and cleanup in your own record. Rerun to reset. The scripted checks never write learner
progress.
