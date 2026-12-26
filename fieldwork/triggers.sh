#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) first=2 last=5 ;;
    depot) first=7 last=3 ;;
    *) exit 2 ;;
esac
check() {
    observed=$(sql "$2")
    echo "$1 $observed"
    [ "$observed" = "$3" ] || {
        echo "Expected $1 $3" >&2
        exit 1
    }
}
check version "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql "CREATE TABLE jobs(id int PRIMARY KEY, units int NOT NULL);
     CREATE TABLE requests(id int, units int);
     CREATE TABLE copies(id int, depth int);
     CREATE TABLE batches(n int, prior int, final int);
     CREATE TABLE settled(id int, units int);
     CREATE TABLE ddl(tag text, obj text)"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
rows() {
    check "$1" "SELECT coalesce(string_agg(t::text,',' ORDER BY id,t::text),'-') FROM $2 t" "$3"
}
rows opening jobs -
# tgtype flags are ROW=1, BEFORE=2, INSERT=4 and UPDATE=16.
check structure "SELECT count(*) FILTER (WHERE tgtype=7),
    count(*) FILTER (WHERE tgtype=16 AND tgoldtable IS NOT NULL AND tgnewtable IS NOT NULL),
    count(*) FILTER (WHERE tgtype=17 AND tgdeferrable AND tginitdeferred)
    FROM pg_trigger WHERE tgrelid='jobs'::regclass AND NOT tgisinternal AND tgenabled IN ('O','A')" '2|1|1'
insert="INSERT INTO jobs VALUES(1,$first),(2,$last)"
echo "$site $insert"
sql "EXPLAIN (COSTS OFF) $insert" > "$work/plan"
cat "$work/plan"
grep -q 'Insert on requests' "$work/plan"
grep -q 'Insert on jobs' "$work/plan"
sql "$insert"
a=$((first * 2 + 1))
b=$((last * 2 + 1))
before="(-2,1),(-1,1),(1,$a),(2,$b)"
rows raw requests "(-2,0),(-1,0),(1,$first),(2,$last)"
rows normalized jobs "$before"
rows recursion copies "(-2,2),(-1,2),(1,1),(2,1)"
check tentative 'BEGIN; CREATE TABLE abandoned(i int); SELECT * FROM ddl; ROLLBACK' 'CREATE TABLE|public.abandoned'
sql 'CREATE TABLE kept(i int); ALTER TABLE kept ADD COLUMN j int'
check objects "SELECT to_regclass('abandoned') IS NULL, to_regclass('kept')" 't|kept'
check ddl "SELECT * FROM ddl" 'CREATE TABLE|public.kept'

# A psql command boundary drains notifications before the local echo marker.
mkfifo "$work/in" "$work/out"
connect() {
    psql -XAtq -v ON_ERROR_STOP=1 < "$work/in" > "$work/out" 2>&1 &
    listener=$!
    exec 4> "$work/in" 5< "$work/out"
}
disconnect() {
    exec 4>&- 5<&-
    wait "$listener"
}
observe() {
    echo "listener > $1"
    printf '%s;\nSELECT WHERE false;\n%s\n' "$1" '\echo done' >&4
    reply=
    while IFS= read -r line; do
        case "$line" in
            done) break ;;
            'Asynchronous notification "dispatch" with payload "'*'" received from server process with PID '*)
                line=${line#*payload \"}
                line=${line%%\"*}
                line="alert=$line"
                ;;
        esac
        reply=$reply${reply:+,}$line
    done <&5
    echo "received ${reply:--}"
    [ "$line" = done ] && [ "${reply:--}" = "$2" ] || {
        echo "Expected reply $2" >&2
        exit 1
    }
}
connect
channels='SELECT * FROM pg_listening_channels()'
observe "BEGIN; LISTEN dispatch; ROLLBACK; $channels" -
sql "NOTIFY dispatch, 'unregistered'"
observe "LISTEN dispatch; $channels" dispatch
update='UPDATE jobs SET units=units+id WHERE id>0'
sum=$((a + b))
mkfifo "$work/write" "$work/ack"
for decision in ROLLBACK COMMIT; do
    psql -XAtq -v ON_ERROR_STOP=1 < "$work/write" > "$work/ack" &
    writer=$!
    exec 6> "$work/write" 7< "$work/ack"
    echo "writer > BEGIN; $update"
    echo "BEGIN; $update; SELECT count(*), (SELECT count(*) FROM settled) FROM batches;" >&6
    read -r pending <&7
    echo "pending $pending"
    [ "$pending" = '1|0' ] || exit 1
    observe 'SELECT count(*) FROM batches' 0
    echo "writer > $decision"
    echo "$decision;" >&6
    exec 6>&- 7<&-
    wait "$writer"
    if [ "$decision" = ROLLBACK ]; then
        observe 'SELECT count(*) FROM batches' 0
        rows rolled jobs "$before"
        rows cancelled settled -
    fi
done
observe 'SELECT WHERE false' alert=2
rows committed jobs "(-2,1),(-1,1),(1,$((a + 1))),(2,$((b + 2)))"
rows deferred settled "(1,$((a + 1))),(2,$((b + 2)))"
check bulk 'SELECT * FROM batches' "2|$sum|$((sum + 3))"
observe BEGIN -
sql 'UPDATE jobs SET units=0 WHERE false'
observe 'SELECT count(*) FROM batches' 2
observe COMMIT alert=0
check empty 'SELECT * FROM batches WHERE n=0' '0|0|0'
disconnect
sql 'UPDATE jobs SET units=units+4 WHERE id=1'
check receipts 'SELECT * FROM settled ORDER BY id,units' "1|$((a + 1))
1|$((a + 5))
2|$((b + 2))"
connect
observe "$channels" -
observe "LISTEN dispatch; $channels" dispatch
observe 'SELECT * FROM batches WHERE n=1' "1|$((a + 1))|$((a + 5))"
sql "BEGIN; NOTIFY dispatch, 'live'; NOTIFY dispatch, 'live'; COMMIT"
observe 'SELECT WHERE false' alert=live
disconnect
echo "Verified $release $site triggers."
