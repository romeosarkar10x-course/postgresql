#!/bin/sh
set -eu
lab_major=${1%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$1" ]
case "$2" in
    harbour) allowed=pilot denied=driver role=dispatcher ;;
    depot) allowed=driver denied=pilot role=receiver ;;
esac
umask 077
for package in /packages/*.deb; do dpkg-deb -x "$package" /runtime; done
export PATH=/runtime/usr/sbin:/runtime/usr/bin:$PATH
export LD_LIBRARY_PATH=/runtime/usr/lib/x86_64-linux-gnu
export KRB5RCACHEDIR="$work"
export KRB5_CONFIG="$work/krb5.conf" KRB5_KDC_PROFILE="$work/kdc.conf"
export KRB5CCNAME="FILE:$work/tickets"
realm=LEDGER.TEST
host=db.ledger.test
service=postgres/$host
cat > "$KRB5_CONFIG" << CONF
[libdefaults]
 default_realm = $realm
 dns_lookup_kdc = false
 dns_lookup_realm = false
 dns_canonicalize_hostname = false
 rdns = false
[realms]
 $realm = {
   kdc = 127.0.0.1:1088
 }
[logging]
 kdc = FILE:$work/kdc.log
CONF
cat > "$KRB5_KDC_PROFILE" << CONF
[kdcdefaults]
 kdc_listen = 127.0.0.1:1088
 kdc_tcp_listen = 127.0.0.1:1088
[realms]
 $realm = {
   database_name = $work/principal
   key_stash_file = $work/stash
   acl_file = $work/acl
 }
[dbmodules]
 db_module_dir = $LD_LIBRARY_PATH/krb5/plugins/kdb
CONF
master=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
printf '%s\n' "$master" "$master" | kdb5_util create -s > /dev/null
unset master
for principal in "$service" "$allowed" "$denied"; do
    key=$principal
    if [ "$principal" = "$service" ]; then key=server; fi
    kadmin.local addprinc -randkey "$principal" > /dev/null
    kadmin.local ktadd -k "$work/$key.keytab" "$principal" > /dev/null
done
krb5kdc -n -P "$work/kdc.pid" &
kdc=$!
sql "CREATE ROLE $role LOGIN"
cat >> "$cluster/postgresql.conf" << CONF
listen_addresses = '127.0.0.1'
krb_server_keyfile = '$work/server.keytab'
CONF
echo "crew $allowed@$realm $role" > "$cluster/pg_ident.conf"
cat > "$cluster/pg_hba.conf" << CONF
local postgres postgres peer
host postgres $role 127.0.0.1/32 gss include_realm=1 krb_realm=$realm map=crew
CONF
pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
verify_copy
acquire() { kinit.mit -kt "$work/$1.keytab" "$1@$realm"; }
login() {
    psql -XAtqw "host=$host hostaddr=127.0.0.1 user=$role dbname=postgres gssencmode=disable require_auth=gss" \
        -c 'SELECT current_user,principal,gss_authenticated,encrypted FROM pg_stat_gssapi WHERE pid=pg_backend_pid()'
}
accepted() {
    result=$(login) || {
        tail "$work/log"
        exit 1
    }
    echo "$1 $result"
    [ "$result" = "$role|$allowed@$realm|t|f" ]
}
for attempt in $(seq 1 50); do
    if acquire "$allowed" 2> "$work/error"; then break; fi
    if [ "$attempt" = 50 ]; then
        cat "$work/error" "$work/kdc.log"
        exit 1
    fi
    sleep .1
done
# Preserve a ticket-granting ticket without a PostgreSQL service ticket.
cp "$work/tickets" "$work/initial"
accepted Online
klist.mit | grep -F "$service@$realm"
export KRB5CCNAME="FILE:$work/other"
acquire "$denied"
status=0
login > "$work/error" 2>&1 || status=$?
[ "$status" = 2 ] && grep -F 'GSSAPI authentication failed' "$work/error" || {
    cat "$work/error"
    exit 1
}
grep -F "no match in usermap \"crew\" for user \"$role\" authenticated as \"$denied@$realm\"" "$work/log" || {
    tail "$work/log"
    exit 1
}
kill "$kdc"
wait "$kdc"
export KRB5CCNAME="FILE:$work/initial"
klist.mit | grep -F "krbtgt/$realm@$realm"
if kvno "$service@$realm" > "$work/error" 2>&1; then exit 1; fi
grep -F "Cannot contact any KDC for realm '$realm'" "$work/error"
export KRB5CCNAME="FILE:$work/tickets"
accepted Cached
kdestroy.mit
[ ! -e "$work/tickets" ]
if acquire "$allowed" > "$work/error" 2>&1; then exit 1; fi
grep -F "Cannot contact any KDC for realm '$realm'" "$work/error"
verify_copy
echo "Verified $1 $2 GSSAPI."
