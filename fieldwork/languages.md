# Calculate one dispatch charge in four procedural languages

A dispatch costs 100 cents per unit plus a flat seven cents. Zero units still incur the fee. Unknown units must leave
the charge unknown. A negative count must abort the statement. Can an ordinary user safely call each implementation?

## Prepare once

Cache [both pinned Linux amd64 images](operations.md#two-server-terminal-labs). From the repository root, download the
eleven archives in the [checksum list](languages.sha256) into a fresh directory. Keep the directory for retests.

```sh
archives=$(mktemp -d)
echo "$archives"
while read -r hash file; do
    case "$file" in
        postgresql-*)
            major=${file#*_}
            base=https://apt.postgresql.org/pub/repos/apt/pool/main/p/postgresql-${major%%.*}
            ;;
        libexpat*) base=https://deb.debian.org/debian/pool/main/e/expat ;;
        libpython*) base=https://deb.debian.org/debian/pool/main/p/python3.13 ;;
        libtcl*) base=https://deb.debian.org/debian/pool/main/t/tcl8.6 ;;
    esac
    curl -fsSL "$base/$file" -o "$archives/$file" || break
done < fieldwork/languages.sha256
sh fieldwork/build-languages.sh "$archives"
```

The [builder](build-languages.sh) verifies each archive and extracts just the language packages for that server and the
shared Tcl and Python dependencies into separate offline Docker images. Perl is already present. This is a minimal
runtime for this exercise. It doesn't install packages on the host or provide every optional interpreter module. Keep
the images and their IDs in `.languages/` for offline use. Rebuild if the images are pruned.

## Contract and prediction

Submit only SQL you trust. The file runs as the superuser of a disposable cluster inside the
[bounded offline runner](offline.sh). The fixture installs the languages and supplies login roles `maker`, `clerk` and
`visitor`. Define these scalar functions in `public` with one integer argument, a bigint result, invoker security and
`CALLED ON NULL INPUT`. Implement the arithmetic and validation inside each language.

| Function          | Language   | Required SQLSTATE for negative units |
| ----------------- | ---------- | ------------------------------------ |
| charge_plpgsql    | plpgsql    | P0001                                |
| charge_pltcl      | pltcl      | 38000                                |
| charge_plperl     | plperl     | 38000                                |
| charge_plpython3u | plpython3u | XX000                                |

Include `negative units` in every error. Remove default PUBLIC execution rights and grant execution only to `clerk`
among the fixture roles. Before running, predict the stored cents for NULL, zero, 12 and 2147483647. Predict what
happens to an insert with −1 unit. Which languages can a schema owner use to create a function? Which allow that
function to read a file as the operating system account running PostgreSQL?

## Harbour walkthrough

```sh
cat > harbour-languages.sql << 'SQL'
BEGIN;
CREATE FUNCTION charge_plpgsql(n integer) RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN
    IF n < 0 THEN RAISE EXCEPTION 'negative units'; END IF;
    RETURN n::bigint * 100 + 7;
END
$$;
CREATE FUNCTION charge_pltcl(integer) RETURNS bigint LANGUAGE pltcl AS $$
    if {[argisnull 1]} { return_null }
    if {$1 < 0} { error "negative units" }
    return [expr {$1 * 100 + 7}]
$$;
CREATE FUNCTION charge_plperl(integer) RETURNS bigint LANGUAGE plperl AS $$
    my ($n) = @_;
    return undef unless defined $n;
    die "negative units" if $n < 0;
    return $n * 100 + 7;
$$;
CREATE FUNCTION charge_plpython3u(n integer) RETURNS bigint LANGUAGE plpython3u AS $$
    if n is None:
        return None
    if n < 0:
        plpy.error("negative units")
    return n * 100 + 7
$$;
REVOKE EXECUTE ON FUNCTION charge_plpgsql(integer), charge_pltcl(integer),
    charge_plperl(integer), charge_plpython3u(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION charge_plpgsql(integer), charge_pltcl(integer),
    charge_plperl(integer), charge_plpython3u(integer) TO clerk;
COMMIT;
SQL
```

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh languages "$pin" harbour harbour-languages.sql
done
```

Read the run in two stages. Expected errors appear even on success. Look for the final `Verified` line and exit 0.

1. **Who can define code?** The runner removes PUBLIC language USAGE for each trusted language, observes SQLSTATE 42501
   as `maker`, grants USAGE and retries in that role's schema. PL/pgSQL can call SQL functions subject to permissions,
   so the call to `pg_read_file` fails. Trusted Tcl lacks the `open` command at runtime. Trusted Perl rejects `open`
   during validation, then accepts a harmless replacement. The untrusted variants `pltclu` and `plperlu` would change
   this boundary. PL/Python offers only an untrusted implementation here. Only a superuser can define the Python probe.
   Yet `maker` can execute it via the default PUBLIC grant and see `file sample` from the disposable file. Invoker
   security governs SQL privileges. It cannot confine Python file access. Review every untrusted body and restrict
   execution in the creation transaction.
2. **What crosses the language boundary?** PL/pgSQL uses typed SQL arithmetic. Widen before multiplying. Tcl gets text
   for this scalar, uses `argisnull` to distinguish NULL from an empty string, and sends the decimal result back through
   bigint input. Perl receives a scalar in `@_`, uses numeric context for multiplication and maps `undef` to NULL.
   Python gets an `int` or `None` and returns a value converted to bigint. These implementations produce NULL, 7, 1207
   and 214748364707. Compare the client errors from RAISE, Tcl error, Perl die and plpy.error. The codes above describe
   these specific paths. An explicit custom error can change a code. The clerk's rejected insert leaves no receipt. A
   fresh session reads four committed rows per language, 16 total. The visitor encounters a function permission error
   before evaluating the body.

**Failure case.** Replace `unless defined $n` with `unless $n`. Predict the wrong receipt, rerun and locate
`(plperl,0,)`. A false value and a missing value now take the same branch. Restore the check and repeat.

## Depot without hints

Close the walkthrough and write `depot-languages.sql` from the contract. Use 307 and −92 in place of 12 and −1. Run
`./fieldwork/run.sh languages 18.7 depot depot-languages.sql` and repeat on 17.12. The [runner](languages.sh) also
checks catalog properties, client replies and stored rows. Leave its implementation and the
[test cases](../tests/languages.sh) closed until review.

Save your SQL, predictions, release, site, exact commands, exit status and combined output, including the opening count,
rejected writes and final rows. Explain each conversion and identify the phase and privilege responsible for each
rejection. A reviewer should reproduce the receipts on both versions, inspect all four bodies and grants, and ask why an
ordinary caller can read the sample through Python. Record any hints. Each run resets the cluster. Copy the printed
container name into `docker ps -a --filter name=NAME` and save the empty result as cleanup evidence. For a scripted
retest run `sh tests/languages.sh "$archives"`. It checks rejection of a damaged package copy first.
