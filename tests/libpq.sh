#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
if [ "$#" = 1 ]; then sh fieldwork/build-libpq.sh "$1"; fi
sed -n "/^cat > harbour-libpq.sql << 'SQL'$/,/^SQL$/p" fieldwork/libpq.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE VIEW garbage AS SELECT oid AS blob FROM pg_largeobject_metadata m
WHERE NOT EXISTS (SELECT FROM attachments WHERE blob=m.oid)
  AND NOT EXISTS (SELECT FROM archive WHERE blob=m.oid);
SQL
sed '/EXCEPT SELECT blob FROM archive/d;s/FROM attachments$/FROM attachments;/' "$scratch/example" > "$scratch/archive"
sed 's/EXCEPT SELECT blob FROM attachments/WHERE oid NOT IN (SELECT blob FROM attachments)/' "$scratch/example" > "$scratch/null"
sed 's/CREATE VIEW/CREATE TABLE/' "$scratch/example" > "$scratch/stale"
sed 's/FROM archive;/FROM archive UNION ALL SELECT NULL::oid;/' "$scratch/example" > "$scratch/extra"
run() {
    status=0
    ./fieldwork/run.sh libpq "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if grep -Ei 'password|SCRAM|SASL|mismatched message|[a-f0-9]{48}' "$scratch/log"; then exit 1; fi
    [ "$status" = 0 ] || return 0
    # Match in wire order, ignoring unstable lengths, OIDs and error locations.
    awk '
      BEGIN {
          simple = "F:Query B:RowDescription B:DataRow B:CommandComplete B:ReadyForQuery "
          bind = "F:Parse F:Bind F:Describe F:Execute F:Sync B:ParseComplete B:BindComplete "
          lookup = bind "B:RowDescription B:DataRow B:ReadyForQuery "
          cancel = "F:Query B:ErrorResponse B:ReadyForQuery "
          pipeline = "F:Parse F:Parse F:Parse F:Sync F:Parse F:Sync B:CommandComplete B:ErrorResponse "
          recovery = "B:ReadyForQuery B:DataRow B:ReadyForQuery "
          input = "B:CopyInResponse F:CopyDone B:CommandComplete B:ReadyForQuery "
          output = "B:CopyOutResponse B:CopyDone B:CommandComplete B:ReadyForQuery"
          n = split(simple lookup lookup cancel lookup pipeline recovery input output, order)
      }
      $1 ":" $3 == order[i+1] {i++}
      END {exit i!=n}' "$scratch/log"
    grep -Eq '^F[[:space:]]+[0-9]+[[:space:]]+Bind.* 0 1 3 .* 1 0$' "$scratch/log"
    grep -Eq '^F[[:space:]]+[0-9]+[[:space:]]+Bind.* 1 1 1 4 .* 1 1$' "$scratch/log"
    for mark in 'F StartupMessage' 'B Authentication 10' 'B Authentication 11' 'B Authentication 12' 'B Authentication 0' \
        'B BackendKeyData [redacted]' 'F CancelRequest [redacted]' 'SQLSTATE 57014' 'SQLSTATE 22012' 'SQLSTATE 42501' \
        'COPY round trip 7 8' "blocking text=binary $5" "async recovered $5" "pipeline rolled back, skipped, recovered $5" \
        "embedded $5" "reader verified $6 bytes after rollback" "unreferenced before cleanup: $7"; do
        grep -Fxq "$mark" "$scratch/log"
    done
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour libpq." 257 65543 1
    run depot alternative 0 "Verified $release depot libpq." 65539 131101 3
    for error in archive null stale extra; do
        run harbour "$error" 1 'Expected only unreferenced large objects.'
    done
done
