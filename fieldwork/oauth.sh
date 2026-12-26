#!/bin/sh
set -eu
lab_major=18
export PATH=/opt/course/bin:/usr/bin:/bin LD_LIBRARY_PATH=/opt/course/lib:/runtime
. /fieldwork/cluster.sh
[ "$(sql 'SHOW server_version')" = 18.7-course ]
case "$2" in
    harbour) role=courier subject=pilot scope=dispatch ;;
    depot) role=receiver subject=driver scope=unload ;;
    *) exit 2 ;;
esac
sql "CREATE ROLE $role LOGIN"
echo "oauth_validator_libraries = 'lab_issuer'" >> "$cluster/postgresql.conf"
echo "crew $subject $role" > "$cluster/pg_ident.conf"
cat > "$cluster/pg_hba.conf" << EOF_HBA
local postgres $role oauth issuer="https://127.0.0.1:8443" scope="$scope" map=crew
local all postgres trust
EOF_HBA
pg_ctl -D "$cluster" -l "$work/log" -w restart
verify_copy
cd "$work"
umask 077
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=issuer.test \
    -addext subjectAltName=IP:127.0.0.1 -keyout key -out cert 2> openssl.log
PGUSER=$role /node /oauth.cjs "$subject" "$scope"
echo "Verified $1 $2 OAuth."
