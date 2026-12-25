#!/bin/sh
. /fieldwork/cluster.sh
sql "CREATE ROLE builder LOGIN; CREATE ROLE red LOGIN; CREATE ROLE blue LOGIN;
CREATE SCHEMA lab AUTHORIZATION builder; GRANT USAGE ON SCHEMA lab TO red,blue;
ALTER DATABASE postgres SET search_path=lab,pg_catalog;
ALTER DATABASE postgres SET statement_timeout='6s'"
export PGUSER=builder
answer() { sql "$(cat /answer.sql)"; }
expect() {
    observed=$(sql "$1")
    if [ "$observed" != "$2" ]; then
        echo "$1 expected $2, received $observed" >&2
        exit 1
    fi
}
deny() {
    if psql -X -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$1" 2> "$work/error"; then
        echo "Unexpected permission: $1"
        exit 1
    fi
    grep "$2" "$work/error"
}
race() {
    open_writer "BEGIN; $1;"
    PGAPPNAME=challenger psql -Xq -v ON_ERROR_STOP=1 -c "$2" > "$work/racer" 2>&1 &
    racer=$!
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='challenger' AND cardinality(pg_blocking_pids(pid))>0)"
    finish_writer 'COMMIT;'
    wait "$racer" || {
        cat "$work/racer"
        exit 1
    }
}
case "$1" in
    bank)
        answer
        sql "INSERT INTO accounts VALUES (1,100),(2,0),(3,0)"
        race "CALL transfer('a',1,2,40)" "CALL transfer('a',1,2,40)"
        expect "SELECT array_agg(balance ORDER BY id) FROM accounts" '{60,40,0}'
        deny "CALL transfer('b',1,3,80)" 23514
        expect 'SELECT sum(balance),count(*) FROM accounts' '100|3'
        expect 'SELECT count(*),sum(delta) FROM postings' '2|0'
        expect 'SELECT token,account_id,delta FROM postings ORDER BY 1,2' 'a|1|-40
a|2|40'
        if [ "$2" = retest ]; then
            race "CALL transfer('c',1,2,20)" "CALL transfer('d',1,3,25)"
            expect "SELECT array_agg(balance ORDER BY id) FROM accounts" '{15,60,25}'
            expect 'SELECT token,account_id,delta FROM postings ORDER BY 1,2' 'a|1|-40
a|2|40
c|1|-20
c|2|20
d|1|-25
d|3|25'
        fi
        expect "SELECT count(*) FROM (SELECT token FROM postings GROUP BY token HAVING sum(delta)<>0 OR count(*)<>2) p" 0
        expect "SELECT count(*) FROM accounts a WHERE balance<>(CASE WHEN id=1 THEN 100 ELSE 0 END)+coalesce((SELECT sum(delta) FROM postings WHERE account_id=a.id),0)" 0
        ;;
    tickets)
        answer
        race "CALL reserve('A1','Kim',0)" "CALL reserve('A1','Ari',1)"
        expect "SELECT buyer FROM holds WHERE seat='A1'" Kim
        sql "CALL reserve('A1','Ari',11)"
        expect "SELECT buyer FROM holds WHERE seat='A1'" Ari
        if [ "$2" = retest ]; then
            race "CALL reserve('A1','Jo',21)" "CALL reserve('A1','Lee',21)"
            expect "SELECT buyer FROM holds WHERE seat='A1'" Jo
            sql "CALL reserve('B2','Lee',21)"
            expect 'SELECT seat,buyer FROM holds ORDER BY seat' 'A1|Jo
B2|Lee'
        fi
        ;;
    analytics)
        sql "CREATE TABLE visits(buyer int,day date,coins int);
    INSERT INTO visits VALUES (1,'2025-01-31',2),(1,'2025-01-31',3),(1,'2025-02-01',5),(2,'2025-01-31',7),(3,'2025-02-02',11)"
        answer
        expect 'SELECT * FROM cohorts ORDER BY 1' '2025-01-01|2|1
2025-02-01|1|0'
        expect 'SELECT * FROM rolling ORDER BY 1' '2025-01-31|12
2025-02-01|17
2025-02-02|28'
        if [ "$2" = retest ]; then
            sql "INSERT INTO visits VALUES (3,'2025-03-01',13),(3,'2025-03-01',1),(4,'2025-03-02',6)"
            expect "SELECT * FROM rolling WHERE day>='2025-03-01' ORDER BY 1" '2025-03-01|14
2025-03-02|20'
            expect 'SELECT * FROM cohorts ORDER BY 1' '2025-01-01|2|1
2025-02-01|1|1
2025-03-01|1|0'
        fi
        ;;
    tenants)
        answer
        PGUSER=red sql "INSERT INTO notes(id,tenant,body) VALUES(1,'red','a')"
        PGUSER=blue sql "INSERT INTO notes(id,tenant,body) VALUES(2,'blue','b')"
        if [ "$2" = retest ]; then sql "ALTER TABLE notes ADD COLUMN priority int NOT NULL DEFAULT 0"; fi
        for who in red blue; do
            PGUSER=$who expect 'SELECT tenant FROM notes' "$who"
            PGUSER=$who deny "INSERT INTO notes(id,tenant,body) VALUES(9,'other','leak')" 42501
            PGUSER=$who deny "UPDATE notes SET tenant='other'" 42501
            PGUSER=$who sql "UPDATE notes SET body=body||'!'"
            PGUSER=$who deny 'SELECT * FROM audit' 42501
        done
        expect 'SELECT id,body FROM notes ORDER BY id' '1|a!
2|b!'
        expect 'SELECT id,actor FROM audit ORDER BY id' '1|red
2|blue'
        ;;
    events)
        answer
        sql "CALL ingest(1,'2025-01-01',7); CALL ingest(1,'2025-01-01',7); CALL ingest(2,'2025-02-01',9)"
        expect "SELECT count(*),sum(coins),count(DISTINCT tableoid) FROM events" '2|16|2'
        expect 'SELECT id,day,coins FROM events ORDER BY id' '1|2025-01-01|7
2|2025-02-01|9'
        expect "SELECT relkind FROM pg_class WHERE oid='events'::regclass" p
        if [ "$2" = retest ]; then
            sql "BEGIN; CALL expire('2025-02-01'); ROLLBACK;"
            expect "SELECT count(*) FROM events" 2
            sql "CALL expire('2025-02-01')"
            expect "SELECT id,coins FROM events" '2|9'
        fi
        sql "EXPLAIN (ANALYZE,BUFFERS) SELECT * FROM events WHERE day='2025-02-01'; BEGIN; EXPLAIN (ANALYZE,WAL,BUFFERS) INSERT INTO events VALUES (3,'2025-02-02',1); ROLLBACK;"
        ;;
    incident)
        n=20000
        if [ "$2" = retest ]; then n=90000; fi
        sql "CREATE TABLE dispatch(id int PRIMARY KEY, lane int, done boolean); INSERT INTO dispatch SELECT n,CASE WHEN n%100=0 THEN 2 ELSE 1 END,false FROM generate_series(1,$n)n; ANALYZE dispatch"
        report="SELECT id FROM dispatch WHERE lane=2 AND NOT done ORDER BY id DESC LIMIT 10"
        sql "$report" > "$work/before"
        sql "EXPLAIN (ANALYZE,BUFFERS) $report"
        open_writer 'BEGIN; UPDATE dispatch SET done=true WHERE id=1;'
        PGAPPNAME=stuck psql -Xq -v ON_ERROR_STOP=1 -c "UPDATE dispatch SET done=false WHERE id=1" &
        stuck=$!
        await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='stuck' AND cardinality(pg_blocking_pids(pid))>0)"
        sql "SELECT pid,pg_blocking_pids(pid),wait_event FROM pg_stat_activity WHERE application_name='stuck'"
        finish_writer 'ROLLBACK;'
        wait "$stuck"
        answer
        expect "SELECT count(*) FROM dispatch WHERE id BETWEEN 1 AND $n AND lane=CASE WHEN id%100=0 THEN 2 ELSE 1 END AND NOT done" "$n"
        expect "SELECT count(*) FROM dispatch" "$n"
        expect "$report" "$(cat "$work/before")"
        sql "EXPLAIN (ANALYZE,BUFFERS) $report"
        pg_dump -Fc -n lab -f "$work/dump"
        PGUSER=postgres createdb -O builder drill
        pg_restore -e -d drill "$work/dump"
        PGDATABASE=drill expect "SELECT id FROM lab.dispatch WHERE lane=2 AND NOT done ORDER BY id DESC LIMIT 10" "$(cat "$work/before")"
        ;;
esac
