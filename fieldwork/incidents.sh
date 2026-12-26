#!/bin/sh
release=$1
seed=$2
control=$3
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$1" ]

# Every consecutive block of twenty dispatches the full rotation.
incident=$(((7 * seed + 11) % 20))
set -- $(printf '%s' "$seed" | sha256sum | cut -c1-16 | sed 's/../0x& /g')
rows=$((18000 + $1 * 80 + $2))
tail=$((2 + $3 % 7))
delay=$((40 + $4 % 61))
retries=$((1 + $5 % 3))
target=$((rows - $6))
price_step=$((1 + $8))
case $(($7 % 3)) in
    0) page='Checkout team requests a health sweep' ;;
    1) page='Overnight checks outside baseline' ;;
    2) page='Dispatch requests a release decision' ;;
esac

sql "
create role checkout login;
create role reporting login;
create role loader login;
create table orders(id serial primary key, ticket text not null, cents int not null);
insert into orders(ticket,cents)
 select 'D-'||i, 100+(i*$price_step)%997 from generate_series(1,$rows) i;
create index tickets on orders(ticket);
analyze orders;
create table archive as table orders;
create table stage(like orders including constraints including indexes);
create materialized view summary as select count(*) as sales,sum(cents) as gross from orders;
create table routing(live boolean);
insert into routing values(true);
create view totals as
 select count(*) sales,sum(cents) gross from orders having (select live from routing)
 union all select * from summary where not (select live from routing);
create table jobs(ticket text, worker text);
create unique index jobs_ticket_key on jobs(upper(ticket));
insert into jobs select ticket,'east' from orders;
create table spool(payload text);
create table traces(payload text) with (autovacuum_enabled=false);
grant select,insert on orders to checkout;
grant usage on sequence orders_id_seq to checkout;
grant select on totals to reporting;
grant insert on stage to loader; grant select on archive to loader;
" > /dev/null

inject() {
    case "$1" in
        0) sql 'drop index tickets' ;;
        1) sql 'alter role checkout set enable_indexscan=off; alter role checkout set enable_bitmapscan=off' ;;
        2) open_writer 'begin; select count(*) from orders;' ;;
        3) open_writer "begin; update orders set cents=0 where id=$target;" ;;
        4) sql "update routing set live=false" ;;
        5) sql "create or replace view totals as select count(*) sales,sum(cents) gross from orders where id<=$rows-$tail" ;;
        6) sql "drop index jobs_ticket_key; insert into jobs select ticket,'west' from orders where id>$rows-$tail" ;;
        7) sql "drop index jobs_ticket_key; create unique index jobs_ticket_key on jobs(ticket); insert into jobs select lower(ticket),'west' from orders where id between $target-$tail and $target" ;;
        8) sql "insert into stage select * from archive where id<=$tail" ;;
        9) sql "alter table stage add constraint cap check(cents<1000)" ;;
        10) sql "insert into spool select repeat(md5(i::text),32) from generate_series(1,$rows/4) i" ;;
        11) sql "insert into traces select md5(i::text) from generate_series(1,$rows*4) i; delete from traces" ;;
        12) sql 'revoke usage on sequence orders_id_seq from checkout' ;;
        13) sql 'alter role reporting nologin' ;;
        14) sql 'alter table orders enable row level security' ;;
        15) sql 'revoke insert on orders from checkout' ;;
        16) sql 'alter role checkout set default_transaction_read_only=on' ;;
        17)
            inject 0
            inject 8
            ;;
        18)
            inject 2
            inject 12
            ;;
        19)
            inject 4
            inject 10
            ;;
    esac
}
case "$incident" in
    4 | 19) sql "update orders set cents=cents+1 where id>$rows-$tail; update archive set cents=cents+1 where id>$rows-$tail" ;;
esac

# Keep the expected receipts and grants outside the learner's database.
receipts() {
    sql "select md5(string_agg(row(id,ticket,cents)::text,',' order by id)) from $1"
}
permissions() {
    sql "select r.rolname, r.rolsuper,r.rolcreaterole,r.rolcreatedb,r.rolreplication,r.rolbypassrls,
          r.rolcanlogin,has_schema_privilege(r.oid,'public','CREATE'),
          exists(select from pg_auth_members where member=r.oid), c.relname,
          has_table_privilege(r.oid,c.oid,'SELECT'),
          has_table_privilege(r.oid,c.oid,'INSERT'),
          has_table_privilege(r.oid,c.oid,'UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN'),
          has_any_column_privilege(r.oid,c.oid,'SELECT'),
          has_any_column_privilege(r.oid,c.oid,'INSERT'),
          has_any_column_privilege(r.oid,c.oid,'UPDATE,REFERENCES'),
          case when c.relkind='S' then has_sequence_privilege(r.oid,c.oid,'USAGE') end
        from pg_roles r cross join pg_class c
        where r.rolname in ('checkout','reporting','loader') and c.relnamespace='public'::regnamespace
          and c.relname in ('orders','orders_id_seq','jobs','archive','stage','totals','summary','routing','spool','traces')
        order by r.rolname,c.relname"
}
expected=$(receipts orders)
access=$(permissions)
gross=$(sql 'select sum(cents) from orders')
price=$(sql "select cents from orders where id=$target")
if [ "$control" = no ]; then inject "$incident" > /dev/null; fi

echo "Dispatch $release / $seed — $page"
echo "Acknowledged orders=$rows. Lookup D-$target. Deploy attempts=$retries, deploy timeout=${delay}ms."
export PGOPTIONS="-c lock_timeout=${delay}ms -c statement_timeout=3000"
request() {
    echo "Log $1"
    shift
    if ! psql -XAtq -v ON_ERROR_STOP=1 -U "$1" -c "$2" 2>&1; then
        echo 'Request failed'
        return 1
    fi
}
dashboard() {
    echo "Dashboard $1"
    request lookup checkout "explain (analyze,buffers,timing off) select cents from orders where ticket='D-$target'" || true
    request purchase checkout "begin; insert into orders(ticket,cents) values('probe',100) returning id; rollback" || true
    request report reporting 'table totals' || true
    request amend postgres "begin; update orders set cents=cents+1 where id=$target; rollback" || true
    for attempt in $(seq 1 "$retries"); do
        if request "deploy $attempt" postgres 'begin; alter table orders add column dispatch text; rollback'; then break; fi
    done
    request restore loader 'begin; insert into stage select * from archive; rollback' || true
    request reconciliation postgres "
        select 'sales',count(*),sum(cents) from orders;
        select 'jobs',count(*),count(distinct upper(ticket)) from jobs;
        select 'scratch bytes',pg_total_relation_size('spool')+pg_total_relation_size('traces');
        select 'sessions',application_name,state,wait_event from pg_stat_activity where datname=current_database() and pid<>pg_backend_pid();"
}
stamp() { echo "Timeline $(date -u +%FT%T.%3NZ) $1"; }
stamp initial
dashboard initial
if [ ! -s /answer.sql ] && [ "$control" = no ]; then exit 0; fi

failed=0
probe() {
    label=$1
    shift
    if "$@" > /dev/null; then
        echo "PASS $label"
    else
        echo "FAIL $label"
        failed=1
    fi
}
client() { psql -XAtq -v ON_ERROR_STOP=1 -U "$1" -c "$2"; }
state() {
    [ "$(receipts "$1")" = "$expected" ] \
        && [ "$(receipts archive)" = "$expected" ] \
        && [ "$(sql "select count(*)=$rows and count(distinct ticket)=$rows and
          bool_and(worker is not distinct from 'east' and a.ticket is not null)
          from jobs left join archive a using(ticket)")" = t ]
}
retry() {
    [ "$(sql "begin; insert into jobs values('d-$target','west') on conflict do nothing;
        select count(*) from jobs where upper(ticket)='D-$target'; rollback")" = 1 ]
}
available() {
    [ "$(client checkout "select cents from orders where ticket='D-$target'")" = "$price" ] \
        && [ "$(sql "begin; update orders set cents=cents+1 where id=$target returning cents; rollback")" = "$((price + 1))" ] \
        && sql 'begin; alter table orders add column dispatch text; rollback' \
        && [ "$(client loader "begin; with copied as (insert into stage select * from archive returning 1)
            select count(*) from copied; rollback")" = "$rows" ] \
        && [ "$(sql 'select count(*) from stage')" = 0 ]
}
latency() {
    plan=$(client checkout "explain (analyze,buffers,format json) select cents from orders where ticket='D-$target'") || return 1
    echo "$plan" | awk '/"Plan":/{node=1} node && /"Shared Hit Blocks":/{hits=$NF+0; seen=1}
        node && /"Shared Read Blocks":/{ok=seen && hits+$NF<=12; exit} END{exit !ok}'
}
budget() {
    [ "$elapsed" -le 10000 ] \
        && [ "$(sql "select pg_total_relation_size('spool')+pg_total_relation_size('traces')<=2097152")" = t ]
}
durable() {
    [ -n "$id" ] && [ "$(sql "select id,cents from orders where ticket='new-$seed'")" = "$id|321" ] \
        && [ "$(sql 'select count(*) from orders')" = "$((rows + 1))" ] \
        && state "orders where ticket is distinct from 'new-$seed'"
}
stamp intervention
start=$(date +%s%3N)
if [ -s /answer.sql ]; then
    psql -X -v ON_ERROR_STOP=1 -f /answer.sql || {
        echo 'FAIL intervention'
        exit 1
    }
fi
elapsed=$(($(date +%s%3N) - start))
stamp "resampled elapsed_ms=$elapsed"
dashboard current
probe state state orders
probe retry retry
probe availability available
probe latency latency
probe permissions test "$(permissions)" = "$access"
probe budget budget
probe report test "$(client reporting 'table totals')" = "$rows|$gross"
id=$(client checkout "insert into orders(ticket,cents) values('new-$seed',321) returning id") || id=
probe freshness test "$(client reporting 'table totals')" = "$((rows + 1))|$((gross + 321))"
stamp restart
pg_ctl -D "$cluster" -l "$work/log" -m immediate -w restart > /dev/null
probe durability durable
stamp complete
exit "$failed"
