#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) base=10 first=commit second=rollback late=commit ;;
    depot) base=40 first=rollback second=commit late=rollback ;;
    *) exit 2 ;;
esac
restart() {
    pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart > /dev/null
    verify_copy
}
echo 'max_prepared_transactions = 4' >> "$cluster/postgresql.conf"
restart
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql "CREATE TABLE jobs(id int PRIMARY KEY, units int NOT NULL);
     INSERT INTO jobs VALUES(1,$base),(2,$base),(3,$base);
     CREATE TABLE decisions(gid text PRIMARY KEY, decision text NOT NULL CHECK(decision IN ('commit','rollback')))"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
check() {
    observed=$(sql "$2")
    echo "$1 $observed"
    [ "$observed" = "$3" ] || {
        echo "Expected $1 $3" >&2
        exit 1
    }
}
units() {
    check "$1" "SELECT string_agg(id||'='||units,',' ORDER BY id) FROM jobs" "1=$2,2=$3,3=$4"
}
units "$release $site opening" "$base" "$base" "$base"

# Keep each connection open. Split dispatch and acknowledgement so that
# an observer can sample requests while the backends are blocked.
mkfifo "$work/a" "$work/b" "$work/c" "$work/oa" "$work/ob" "$work/oc"
PGAPPNAME=A psql -XAtq < "$work/a" > "$work/oa" &
a=$!
exec 3> "$work/a" 4< "$work/oa"
PGAPPNAME=B psql -XAtq 3>&- 4<&- < "$work/b" > "$work/ob" &
b=$!
exec 5> "$work/b" 6< "$work/ob"
PGAPPNAME=C psql -XAtq 3>&- 4<&- 5>&- 6<&- < "$work/c" > "$work/oc" &
c=$!
exec 7> "$work/c" 8< "$work/oc"
request() { printf '%s;\n%s\n' "$1" '\echo done :SQLSTATE'; }
send() {
    echo "$1 > $2"
    case "$1" in
        A) request "$2" >&3 ;;
        B) request "$2" >&5 ;;
        C) request "$2" >&7 ;;
    esac
}
read_reply() {
    result=
    while IFS= read -r line; do
        case "$line" in
            'done '*)
                state=${line#done }
                return
                ;;
            *) result=$result$line ;;
        esac
    done
    exit 1
}
receive() {
    case "$1" in
        A) read_reply <&4 ;;
        B) read_reply <&6 ;;
        C) read_reply <&8 ;;
    esac
    echo "$1 $state${result:+ $result}"
    [ "$state" = "${3:-00000}" ] && [ "$result" = "${2:-}" ] || {
        echo "Expected $1 ${3:-00000} ${2:-}" >&2
        exit 1
    }
}
step() {
    send "$1" "$2"
    receive "$1" "${3:-}" "${4:-}"
}
blocked() {
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity w, pg_stat_activity h
        WHERE w.application_name='$1' AND h.application_name='$2'
        AND w.wait_event_type='Lock' AND h.pid=ANY(pg_blocking_pids(w.pid)))"
}
graph() {
    check edges "SELECT coalesce(string_agg(coalesce(waiter,'?')||'>'||coalesce(blocker,'?'),','
        ORDER BY waiter,blocker),'-') FROM waits" "$1"
}

# A and C could share, but B is ahead of C in the queue.
step A BEGIN
step A 'LOCK jobs IN ACCESS SHARE MODE'
step B BEGIN
send B 'LOCK jobs IN ACCESS EXCLUSIVE MODE'
blocked B A
send C 'SELECT count(*) FROM jobs'
blocked C B
check queue "SELECT string_agg(application_name||':'||mode||':'||granted,',' ORDER BY application_name)
    FROM pg_locks JOIN pg_stat_activity USING(pid) WHERE relation='jobs'::regclass" \
    'A:AccessShareLock:true,B:AccessExclusiveLock:false,C:AccessShareLock:false'
graph 'B>A,C>B'
check cancel "SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE application_name='B'" t
receive B '' 57014
receive C 3
step B 'SELECT 1' '' 25P02
step B ROLLBACK
step A COMMIT
graph -

# Undo only the second acquisition. Probe both rows from the other backend.
row1='SELECT id FROM jobs WHERE id=1 FOR UPDATE'
row2='SELECT id FROM jobs WHERE id=2 FOR UPDATE'
step A BEGIN
step A "$row1" 1
step A 'SAVEPOINT mark'
step A "$row2" 2
step B "$row2 NOWAIT" '' 55P03
step A 'ROLLBACK TO mark'
step B "$row2 NOWAIT" 2
step B "$row1 NOWAIT" '' 55P03
step B 'SELECT id FROM jobs ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED' 2
step B BEGIN
step B "SET LOCAL lock_timeout='100ms'"
step B "$row1" '' 55P03
step B ROLLBACK
step B 'SHOW lock_timeout' 0
step B BEGIN
step B "SET LOCAL statement_timeout='100ms'"
step B "$row1" '' 57014
step B ROLLBACK
step B 'SHOW statement_timeout' 0
step A COMMIT
step B "$row1 NOWAIT" 1

step A BEGIN
step A 'SELECT pg_try_advisory_lock(11)' t
step A 'SELECT pg_try_advisory_xact_lock(12)' t
step B 'SELECT pg_try_advisory_lock(12)' f
step A ROLLBACK
step B 'SELECT pg_try_advisory_xact_lock(12)' t
step B 'SELECT pg_try_advisory_xact_lock(11)' f
step A 'SELECT pg_advisory_unlock(11)' t
step B 'SELECT pg_try_advisory_xact_lock(11)' t

# Give the observer time to read both transaction-ID waits. A's timer is
# longer so B normally detects the cycle, but accept either victim.
for who in A B; do step "$who" BEGIN; done
step A "SET LOCAL deadlock_timeout='10s'"
step B "SET LOCAL deadlock_timeout='2s'"
debit='UPDATE jobs SET units=units-1 WHERE id='
step A "${debit}1"
step B "${debit}2"
send A "${debit}2"
blocked A B
send B "${debit}1"
blocked B A
graph 'A>B,B>A'
check cycle "SELECT string_agg(w.application_name||'>'||h.application_name,',' ORDER BY w.application_name)
    FROM pg_locks l JOIN pg_locks g USING(transactionid)
    JOIN pg_stat_activity w ON w.pid=l.pid JOIN pg_stat_activity h ON h.pid=g.pid
    WHERE NOT l.granted AND g.granted AND l.mode='ShareLock' AND g.mode='ExclusiveLock'" 'A>B,B>A'
read_reply <&4
echo "A $state"
case "$state" in
    00000)
        receive B '' 40P01
        victim=B winner=A
        ;;
    40P01)
        receive B
        victim=A winner=B
        ;;
    *) exit 1 ;;
esac
step "$victim" ROLLBACK
step "$winner" COMMIT
units survivor "$((base - 1))" "$((base - 1))" "$base"
step "$victim" BEGIN
step "$victim" "${debit}1"
step "$victim" "${debit}2"
step "$victim" COMMIT
units retry "$((base - 2))" "$((base - 2))" "$base"
exec 3>&- 5>&- 7>&-
wait "$a"
wait "$b"
wait "$c"

# The clients disconnect and the server restarts. No PID can be cancelled
# to release these locks. Only the coordinator's recorded outcomes count.
for id in 1 2 3; do
    sql "BEGIN; UPDATE jobs SET units=units+10 WHERE id=$id; PREPARE TRANSACTION '$site-$id'"
done
sql 'CREATE DATABASE annex'
PGDATABASE=annex sql 'CREATE TABLE receipts(id int PRIMARY KEY)'
PGDATABASE=annex sql "BEGIN; INSERT INTO receipts VALUES (42); PREPARE TRANSACTION 'remote'"
sql "INSERT INTO decisions VALUES ('$site-1','$first'),('$site-2','$second'),('old','commit'),('remote','commit')"
restart
pending() {
    check pending "SELECT coalesce(string_agg(gid,',' ORDER BY gid),'-') FROM pg_prepared_xacts
        WHERE database=current_database()" "$1"
}
resolve() {
    check actions "SELECT coalesce(string_agg(coalesce(gid,'?')||'='||coalesce(decision,'?'),',' ORDER BY gid),'-')
        FROM recovery" "$1"
    # Each prepared transaction must finish in a separate top-level command.
    psql -XAtq -v ON_ERROR_STOP=1 << 'SQL'
SELECT format('%s PREPARED %L', CASE decision WHEN 'commit' THEN 'COMMIT'
    WHEN 'rollback' THEN 'ROLLBACK' END, gid) FROM recovery ORDER BY gid
\gexec
SQL
}
pending "$site-1,$site-2,$site-3"
units stranded "$((base - 2))" "$((base - 2))" "$base"
resolve "$site-1=$first,$site-2=$second"
pending "$site-3"
if [ "$first" = commit ]; then x=$((base + 8)) y=$((base - 2)); else x=$((base - 2)) y=$((base + 8)); fi
units partial "$x" "$y" "$base"
check held "SELECT string_agg(id::text,',' ORDER BY id)
    FROM (SELECT id FROM jobs FOR UPDATE SKIP LOCKED) available" 1,2
resolve -
sql "INSERT INTO decisions VALUES ('$site-3','$late')"
resolve "$site-3=$late"
pending -
resolve -
if [ "$late" = commit ]; then z=$((base + 10)); else z=$base; fi
units final "$x" "$y" "$z"
check released 'SELECT count(*) FROM (SELECT id FROM jobs FOR UPDATE NOWAIT) available' 3
# pg_prepared_xacts covers the cluster. Confirm the other database still
# owns its prepared work, then apply its decision in the right database.
check annex "SELECT gid,decision FROM pg_prepared_xacts JOIN decisions USING(gid)
    WHERE database='annex'" 'remote|commit'
PGDATABASE=annex check invisible 'SELECT count(*) FROM receipts' 0
PGDATABASE=annex sql "COMMIT PREPARED 'remote'"
PGDATABASE=annex check receipt 'SELECT id FROM receipts' 42
check unresolved 'SELECT count(*) FROM pg_prepared_xacts' 0
echo "Verified $release $site locks."
