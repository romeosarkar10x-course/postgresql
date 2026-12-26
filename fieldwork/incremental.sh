#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
cd "$work"
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
case "$site" in
    harbour) n=10 ;;
    depot) n=70 ;;
esac
echo "summarize_wal = on" >> "$cluster/postgresql.conf"
pg_ctl -D "$cluster" -l log -m fast -w restart > /dev/null
sql "CREATE TABLE parcels(id int PRIMARY KEY, label text);
     INSERT INTO parcels SELECT i,repeat('a',200) FROM generate_series(1,10000) i;
     CREATE TABLE receipts(id int PRIMARY KEY);
     CREATE ROLE keeper LOGIN;
     GRANT CREATE ON SCHEMA public TO keeper;
     CREATE TABLE edges(child text, dependency text);
     CREATE TABLE targets(name text);
     GRANT SELECT ON edges,targets TO keeper"
PGUSER=keeper psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
heap=$(sql "SELECT pg_relation_filepath('parcels')")
delta=${heap%/*}/INCREMENTAL.${heap##*/}
mkdir chain
for point in full middle tip; do
    sql "INSERT INTO receipts VALUES ($n); UPDATE parcels SET label='$n' WHERE id=$n"
    set --
    if [ "$point" != full ]; then
        set -- "--incremental=chain/$previous/backup_manifest"
    fi
    pg_basebackup -c fast -X fetch -D "chain/$point" "$@"
    pg_verifybackup "chain/$point"
    if [ "$point" != full ]; then
        test -s "chain/$point/$delta"
    fi
    echo "backup=$point receipt=$n"
    previous=$point
    n=$((n + 1))
done
await_sql 'SELECT EXISTS(SELECT FROM pg_available_wal_summaries())'
sql "SELECT 'summary',tli,start_lsn,end_lsn FROM pg_available_wal_summaries() ORDER BY start_lsn"
set -- chain/tip/pg_wal/????????????????????????
wal=tip/pg_wal/${1##*/}
file=tip/$delta
stale=old_$site
cp -a chain/full "chain/$stale"
sql "INSERT INTO targets VALUES ('tip');
     INSERT INTO edges VALUES ('tip','middle'),('middle','full'),('tip','$file'),('tip','$wal'),
       ('$stale','$stale/backup_manifest')"
# Never pass user-supplied paths to rm. Check the entire fixed candidate list first.
for item in tip middle full "$file" "$wal" "$stale/backup_manifest" "$stale"; do
    test -e "chain/$item"
    decision=$(sql "SELECT EXISTS(SELECT FROM protected WHERE name='$item')")
    case "$item" in
        "$stale" | "$stale/backup_manifest")
            [ "$decision" = f ] || {
                echo 'Obsolete copy blocked.' >&2
                exit 1
            }
            ;;
        *)
            [ "$decision" = t ] || {
                echo "Unprotected dependency $item" >&2
                exit 1
            }
            ;;
    esac
done
[ "$(sql "SELECT count(*)=5 FROM protected")" = t ] || {
    echo 'Return exactly one row per required name.' >&2
    exit 1
}
sql "UPDATE targets SET name='middle'"
[ "$(sql "SELECT array_agg(name ORDER BY name)=ARRAY['full','middle'] FROM protected")" = t ] || {
    echo 'Expected only full and middle after changing targets.' >&2
    exit 1
}
sql "UPDATE targets SET name='tip'"
for item in full middle tip "$file" "$wal" "$stale"; do
    test -e "chain/$item"
    if [ "$(sql "SELECT EXISTS(SELECT FROM protected WHERE name='$item')")" = t ]; then
        echo "ALERT blocked expiry of $item while present"
        continue
    fi
    [ "$item" = "$stale" ] || exit 1
    rm -rf "chain/$item"
done
test ! -e "chain/$stale"
echo "Expired $stale"
pg_ctl -D "$cluster" -m fast -w stop > /dev/null

reject() {
    pattern=$1
    shift
    if "$@" > failure 2>&1; then
        echo "Unexpected success: $*" >&2
        exit 1
    fi
    cat failure
    grep -Eiq "$pattern" failure
}
restore() {
    pg_verifybackup standby
    pg_ctl -D "$work/standby" -l restore.log -w start > /dev/null || {
        cat restore.log
        exit 1
    }
    [ "$(sql 'SHOW data_directory')" = "$work/standby" ]
    actual=$(sql "SELECT string_agg(id::text,',' ORDER BY id) FROM receipts")
    [ "$actual" = "$2" ]
    [ "$(sql "SELECT count(*)=10000 AND min(id)=1 AND max(id)=10000
        AND bool_and(label IS NOT NULL AND label=CASE WHEN id IN ($2) THEN id::text ELSE repeat('a',200) END) FROM parcels")" = t ]
    echo "fault=$fault last=$1 receipts=$actual"
    pg_ctl -D "$work/standby" -m fast -w stop > /dev/null
    rm -rf standby
}
first=$((n - 3))
for fault in none parent file wal; do
    cp -a chain trial
    case "$fault" in
        none)
            pg_combinebackup -o standby trial/full trial/middle trial/tip
            restore tip "$first,$((first + 1)),$((first + 2))"
            ;;
        parent)
            rm -rf trial/middle
            reject 'starts at LSN .*but expected' pg_combinebackup -o rejected trial/full trial/tip
            cp -a trial/full standby
            restore full "$first"
            ;;
        file | wal)
            if [ "$fault" = file ]; then
                echo "Damaging $file"
                printf 'BAD!' | dd of="trial/$file" conv=notrunc status=none
                reject 'checksum mismatch.*INCREMENTAL' pg_verifybackup trial/tip
            else
                echo "Removing $wal"
                rm "trial/$wal"
                reject 'WAL parsing failed' pg_verifybackup trial/tip
            fi
            pg_combinebackup -o standby trial/full trial/middle
            restore middle "$first,$((first + 1))"
            ;;
    esac
    rm -rf trial
done
echo "Verified $release $site incremental."
