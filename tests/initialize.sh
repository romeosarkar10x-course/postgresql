#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cat > "$scratch/example" << 'SQL'
CREATE DATABASE harbour TEMPLATE manifest;
\connect harbour
\copy cargo FROM '/tmp/cargo.csv' WITH CSV
SQL
cat > "$scratch/practice" << 'SQL'
CREATE DATABASE depot TEMPLATE manifest;
\connect depot
\copy cargo(item,id) FROM '/tmp/cargo.csv' WITH CSV HEADER
SQL
cat > "$scratch/alternative" << 'SQL'
CREATE DATABASE depot WITH TEMPLATE = manifest STRATEGY = FILE_COPY;
\c depot
COPY public.cargo(item,id) FROM '/tmp/cargo.csv' WITH (FORMAT csv, HEADER true);
SQL
sed 's/TEMPLATE manifest/TEMPLATE template1/' "$scratch/practice" > "$scratch/blank"
cat "$scratch/practice" > "$scratch/partial"
echo 'DELETE FROM cargo WHERE id=8;' >> "$scratch/partial"
cp "$scratch/practice" "$scratch/dirty"
cat >> "$scratch/dirty" << 'SQL'
\connect manifest
INSERT INTO cargo VALUES (1,'stray');
SQL
echo 'SELECT pg_sleep(30)' > "$scratch/slow"
run() {
    expected=$1
    shift
    status=0
    ./fieldwork/run.sh initialize "$release" "$@" > "$scratch/log" 2>&1 || status=$?
    cat "$scratch/log"
    [ "$status" = "$expected" ]
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" = 0 ]; then
        [ "$(grep -c 'Database cluster state: .*shut down$' "$scratch/log")" = 2 ]
        [ "$(grep -Fc "PostgreSQL $release: collate|ctype|encoding|checksums = $1|$1|$2|$3" "$scratch/log")" = 2 ]
        grep -q 'ERROR: .*22023:' "$scratch/log"
        grep -q "Verified $release" "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    # Withhold /tmp tmpfs. Reject this container before touching any cluster.
    image=$(sh manual/postgres-image.sh "$release")
    status=0
    docker run --pull never --rm -i --network none --read-only --user postgres --cap-drop ALL \
        --cpus 1 --memory 128m --memory-swap 128m --pids-limit 16 --tmpfs /var/lib/postgresql:size=1m \
        "$image" timeout -k 1 5 sh -s -- "$release" C.utf8 UTF8 on < fieldwork/initialize.sh > "$scratch/guard" 2>&1 || status=$?
    [ "$status" = 1 ]
    grep -F 'Expected read-only root and temporary /tmp mount.' "$scratch/guard"
    DRILL_TIMEOUT=1 run 124 C.utf8 UTF8 on "$scratch/slow"
    run 0 C.utf8 UTF8 on "$scratch/example"
    grep -q 'Server bytes for café: 5' "$scratch/log"
    run 1 C LATIN1 on "$scratch/practice"
    grep -q 'Settings do not match' "$scratch/log"
    run 3 C LATIN1 off "$scratch/blank"
    grep -q 'relation "cargo" does not exist' "$scratch/log"
    run 1 C LATIN1 off "$scratch/partial"
    grep -q 'Cargo differs' "$scratch/log"
    run 1 C LATIN1 off "$scratch/dirty"
    grep -q 'Template cargo must remain empty' "$scratch/log"
    run 0 C LATIN1 off "$scratch/alternative"
    run 0 C LATIN1 off "$scratch/practice"
    grep -q 'Server bytes for café: 4' "$scratch/log"
done
