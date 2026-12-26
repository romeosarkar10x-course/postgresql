#!/bin/sh
set -eu
release=$1
db=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
umask 077
case "$db" in
    harbour) password_user=clerk cert_user=courier pam_user=porter ;;
    depot) password_user=courier cert_user=clerk pam_user=sorter ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql "CREATE DATABASE $db"
password=$(openssl rand -hex 24)
psql -Xq -v ON_ERROR_STOP=1 << SQL
SET password_encryption = 'scram-sha-256';
CREATE ROLE checker LOGIN;
CREATE ROLE stranger LOGIN;
CREATE ROLE $password_user LOGIN PASSWORD '$password';
CREATE ROLE $cert_user LOGIN;
SQL

issue() {
    dir=$work/$1
    mkdir "$dir"
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc -days 1 \
        -subj "/CN=$1" -addext 'basicConstraints=critical,CA:TRUE' \
        -keyout "$dir/ca.key" -out "$dir/ca.crt"
    for cn in server "$cert_user" stranger; do
        openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc \
            -subj "/CN=$cn" -keyout "$dir/$cn.key" -out "$dir/$cn.csr"
        echo 'extendedKeyUsage=clientAuth' > "$dir/extensions"
        if [ "$cn" = server ]; then
            printf 'extendedKeyUsage=serverAuth\nsubjectAltName=IP:127.0.0.1\n' > "$dir/extensions"
        fi
        openssl x509 -req -in "$dir/$cn.csr" -CA "$dir/ca.crt" -CAkey "$dir/ca.key" \
            -days 1 -extfile "$dir/extensions" -out "$dir/$cn.crt"
    done
    for file in server.key server.crt ca.crt; do cp "$dir/$file" "$cluster/$file"; done
    openssl x509 -in "$dir/server.crt" -noout -fingerprint -sha256
}
issue first
cat >> "$cluster/postgresql.conf" << CONFIG
ssl = on
ssl_ca_file = 'ca.crt'
CONFIG
pg_ctl -D "$cluster" reload > /dev/null
await_sql "SELECT current_setting('ssl')='on'"
# Install the administrative socket rule separately so the diagnostic session survives.
echo 'local postgres postgres peer' > "$cluster/pg_hba.conf"
sed '/^# ident$/,$d' /answer.sql >> "$cluster/pg_hba.conf"
sed '1,/^# ident$/d' /answer.sql > "$cluster/pg_ident.conf"
# Inspect before activation. Reject weaker methods even if they negotiate SCRAM
# with this particular verifier. Limit all grants to the requested database.
[ "$(sql "SELECT count(*) FROM pg_hba_file_rules
    WHERE rule_number IS DISTINCT FROM 1 AND (error IS NOT NULL OR NOT coalesce(
        auth_method='reject' OR (database=ARRAY['$db'] AND (
            (type='local' AND auth_method='peer' AND user_name <@ ARRAY['checker','stranger'])
            OR (type='hostssl' AND address='127.0.0.1' AND netmask='255.255.255.255' AND (
                (auth_method='scram-sha-256' AND user_name=ARRAY['$password_user'])
                OR (auth_method='cert' AND user_name=ARRAY['$cert_user'] AND options=ARRAY['clientcert=verify-full'])
            ))
        )), false))")" = 0 ] || {
    echo 'Invalid or overbroad authentication rule.' >&2
    exit 1
}
[ "$(sql "SELECT count(*) FROM pg_ident_file_mappings WHERE error IS NOT NULL")" = 0 ]

echo "listen_addresses = '127.0.0.1'" >> "$cluster/postgresql.conf"
pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart > /dev/null
verify_copy
[ "$(sql 'SHOW listen_addresses')" = 127.0.0.1 ]
probe="SELECT current_user,coalesce(inet_server_addr()::text,'socket'),ssl,coalesce(client_dn,'-')
    FROM pg_stat_ssl WHERE pid=pg_backend_pid()"
connect() {
    psql -XAtqw -v ON_ERROR_STOP=1 -U "$1" -d "${2:-$db}" -c "$probe"
}
allow() {
    result=$(connect "$1")
    echo "$result"
    [ "$result" = "$1|$2" ]
}
deny() {
    reason=$1
    shift
    status=0
    connect "$@" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 2 ] || ! grep -Fq "$reason" "$work/error"; then
        echo "Expected $reason for $*" >&2
        cat "$work/error" >&2
        exit 1
    fi
    echo "Denied $* ($reason)"
}
echo "$release $db"
allow checker 'socket|f|-'
deny 'Peer authentication failed' stranger
reject='pg_hba.conf rejects connection'
deny "$reject" "$password_user"
tcp() {
    PGHOST=127.0.0.1 PGSSLMODE=verify-full PGSSLROOTCERT="$work/$trust/ca.crt" \
        PGPASSWORD="$password" "$@"
}
certificate() {
    PGSSLCERT="$work/$1/$2.crt" PGSSLKEY="$work/$1/$2.key" tcp "$3" "$4" "$5"
}
trust=first
tcp allow "$password_user" '127.0.0.1/32|t|-'
PGHOST=127.0.0.1 PGSSLMODE=disable PGPASSWORD="$password" deny "$reject" "$password_user"
tcp deny "$reject" stranger
tcp deny "$reject" checker
tcp deny "$reject" "$password_user" postgres
password=incorrect tcp deny 'password authentication failed' "$password_user"
sql "ALTER ROLE $password_user VALID UNTIL '2000-01-01'"
tcp deny 'password authentication failed' "$password_user"
grep -Fq 'expired password' "$work/log"
echo 'Confirmed expired password in server log.'
sql "ALTER ROLE $password_user VALID UNTIL 'infinity'"
tcp allow "$password_user" '127.0.0.1/32|t|-'
tcp deny 'requires a valid client certificate' "$cert_user"
certificate first stranger deny 'certificate authentication failed' "$cert_user"
identity="127.0.0.1/32|t|/CN=$cert_user"
certificate first "$cert_user" allow "$cert_user" "$identity"

issue second
pg_ctl -D "$cluster" reload > /dev/null
trust=second
for attempt in $(seq 1 50); do
    if tcp connect "$password_user" > /dev/null 2>&1; then break; fi
    sleep .1
done
tcp allow "$password_user" '127.0.0.1/32|t|-'
trust=first tcp deny 'certificate verify failed' "$password_user"
certificate first "$cert_user" deny 'unknown ca' "$cert_user"
certificate second "$cert_user" allow "$cert_user" "$identity"
echo "Verified $release $db authentication and key rotation."

# Hold the policy fixed through the provider faults. A working SCRAM rule
# follows each provider so a fallback would be visible as a successful login.
psql -Xq -v ON_ERROR_STOP=1 << SQL
SET password_encryption = 'scram-sha-256';
CREATE ROLE $pam_user LOGIN PASSWORD '$password';
CREATE ROLE directory LOGIN PASSWORD '$password';
CREATE ROLE remoteid LOGIN PASSWORD '$password';
CREATE ROLE dialin LOGIN PASSWORD '$password';
CREATE ROLE direct LOGIN PASSWORD '$password';
CREATE ROLE assumed LOGIN;
SET password_encryption = 'md5';
CREATE ROLE legacy LOGIN PASSWORD '$password';
SQL
cat > "$cluster/pg_hba.conf" << HBA
local postgres postgres peer
hostssl $db $pam_user 127.0.0.1/32 pam pamservice=ledger-pam
hostssl $db directory 127.0.0.1/32 ldap ldapserver=127.0.0.1 ldapport=1389 ldapprefix=uid=
hostssl $db remoteid 127.0.0.1/32 ident
hostssl $db dialin 127.0.0.1/32 radius radiusservers=127.0.0.1 radiusports=18120 radiussecrets=$(openssl rand -hex 16)
hostssl $db direct 127.0.0.1/32 password
hostssl $db legacy 127.0.0.1/32 md5
hostssl $db assumed 127.0.0.1/32 trust
hostssl $db directory,remoteid,dialin,$pam_user 127.0.0.1/32 scram-sha-256
host all all 127.0.0.1/32 reject
HBA
sql 'SELECT line_number,error FROM pg_hba_file_rules WHERE error IS NOT NULL'
[ "$(sql 'SELECT count(*) FROM pg_hba_file_rules WHERE error IS NOT NULL')" = 0 ]
pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart > /dev/null
verify_copy
identity='127.0.0.1/32|t|-'
PGREQUIREAUTH=none tcp allow assumed "$identity"
PGREQUIREAUTH=password tcp allow direct "$identity"
PGREQUIREAUTH=md5 tcp allow legacy "$identity"
for role in direct legacy; do
    password=incorrect tcp deny 'password authentication failed' "$role"
done

start_provider() {
    TEST_PASSWORD="$password" perl /fieldwork/provider.pl "$1" > "$work/events" &
    provider=$!
    for attempt in $(seq 1 50); do
        if grep -qx ready "$work/events"; then return; fi
        sleep .1
    done
    exit 1
}
evidence() {
    grep -Fq "$1" "$work/log"
    echo "Confirmed $1"
}
# Only the private service may handle these credentials. Check the exact
# sequence after each connection, including skipped account callbacks.
[ -s /etc/pam.d/ledger-pam ] && [ -r /etc/pam.d/ledger-pam ] || exit 1
pam=/tmp/ledger-pam
mkdir "$pam"
printf %s "$pam_user" > "$pam/role"
printf %s "$password" > "$pam/password"
touch "$pam/active"
pam_events() {
    [ "$(cat "$pam/events")" = "$1" ]
    sed 's/^/PAM /' "$pam/events"
    : > "$pam/events"
}
PGREQUIREAUTH=password tcp allow "$pam_user" "$identity"
pam_events 'auth allowed
account allowed'
password=incorrect tcp deny 'PAM authentication failed' "$pam_user"
pam_events 'auth denied'
evidence 'pam_authenticate failed'
rm "$pam/active"
tcp deny 'PAM authentication failed' "$pam_user"
pam_events 'auth allowed
account denied'
evidence 'pam_acct_mgmt failed'
touch "$pam/active"
mv "$pam/password" "$pam/offline"
tcp deny 'PAM authentication failed' "$pam_user"
pam_events 'auth unavailable'

start_provider ldap
tcp allow directory "$identity"
password=incorrect tcp deny 'LDAP authentication failed' directory
wait "$provider"
grep -qx 'LDAP result 0' "$work/events"
grep -qx 'LDAP result 49' "$work/events"
evidence 'Invalid credentials'
tcp deny 'LDAP authentication failed' directory
evidence "Can't contact LDAP server"
tcp deny 'Ident authentication failed' remoteid
evidence 'could not connect to Ident server'
start_provider radius
tcp deny 'RADIUS authentication failed' dialin
wait "$provider"
grep -qx 'RADIUS request observed' "$work/events"
evidence 'timeout waiting for RADIUS response from 127.0.0.1'

# Remove only the unavailable providers. Retry the same credentials.
sed -i '/ 127\.0\.0\.1\/32 \(ldap\|ident\|radius\|pam\)/d' "$cluster/pg_hba.conf"
pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart > /dev/null
verify_copy
for role in directory remoteid dialin "$pam_user"; do
    PGREQUIREAUTH=scram-sha-256 tcp allow "$role" "$identity"
done
echo "Verified $release $db provider failures and SCRAM controls."
