#!/bin/sh
release=$1
seed=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql "
create role deploy login;
create role scanner login;
grant create on schema public to deploy;
set role deploy;
create table taps (
    ticket integer primary key,
    gate integer not null check (gate between 1 and 10000),
    fare integer not null check (fare between 1 and 500)
);
insert into taps
select i, 1+(i*37+$seed)%10000, 1+(i*19+$seed)%500
from generate_series(1,2000000) i;
create table rollout (mobile boolean not null);
insert into rollout values(false);
grant select on rollout to scanner;
grant select,insert on taps to scanner;
analyze taps; reset role;
checkpoint;" > /dev/null
run_node() { LD_LIBRARY_PATH=/runtime /node /capstone.cjs "$release" "$seed" "$work/ledger" "$@"; }
run_node
verify_copy
pg_ctl -D "$cluster" -l "$work/log" -m immediate -w restart > /dev/null
verify_copy
run_node grade
echo "Verified $release capstone seed $seed after crash recovery."
