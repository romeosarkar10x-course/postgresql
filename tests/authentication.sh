#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-auth.conf << 'CONF'$/,/^CONF$/p" fieldwork/operations.md | sed '1d;$d' > "$scratch/example"
sed 's/harbour/depot/g;s/clerk/temp/g;s/courier/clerk/g;s/temp/courier/g' "$scratch/example" > "$scratch/practice"
sed 's/staff/team/g;s/checker,stranger/stranger,checker/;s@127.0.0.1/32@127.0.0.1 255.255.255.255@g' "$scratch/practice" > "$scratch/alternative"
sed '1i host all all 127.0.0.1/32 reject' "$scratch/practice" > "$scratch/order"
sed 's/scram-sha-256/md5/' "$scratch/practice" > "$scratch/weak"
sed 's/hostssl/host/' "$scratch/practice" > "$scratch/plain"
sed '$a staff postgres stranger' "$scratch/practice" > "$scratch/map"
sed '/^host all/d' "$scratch/practice" > "$scratch/implicit"
run() {
    status=0
    ./fieldwork/run.sh authentication "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Fq 'Confirmed expired password' "$scratch/log"
        grep -Fq 'certificate verify failed' "$scratch/log"
        grep -Fq 'unknown ca' "$scratch/log"
        grep -Fq "Verified $release $1 authentication and key rotation." "$scratch/log"
        grep -Fq "Verified $release $1 provider failures and SCRAM controls." "$scratch/log"
        case "$1" in
            harbour) pam_user=porter ;;
            depot) pam_user=sorter ;;
        esac
        [ "$(grep -Fxc "$pam_user|127.0.0.1/32|t|-" "$scratch/log")" = 2 ]
        [ "$(grep -Fxc "Denied $pam_user (PAM authentication failed)" "$scratch/log")" = 3 ]
        [ "$(grep '^PAM ' "$scratch/log")" = 'PAM auth allowed
PAM account allowed
PAM auth denied
PAM auth allowed
PAM account denied
PAM auth unavailable' ]
        grep -Fxq 'Confirmed pam_authenticate failed' "$scratch/log"
        grep -Fxq 'Confirmed pam_acct_mgmt failed' "$scratch/log"
        grep -Fxq 'Confirmed Invalid credentials' "$scratch/log"
        grep -Fxq "Confirmed Can't contact LDAP server" "$scratch/log"
        grep -Fxq 'Confirmed could not connect to Ident server' "$scratch/log"
        grep -Fxq 'Confirmed timeout waiting for RADIUS response from 127.0.0.1' "$scratch/log"
        [ "$(grep -Fxc 'Denied directory (LDAP authentication failed)' "$scratch/log")" = 2 ]
        [ "$(grep -Fxc 'directory|127.0.0.1/32|t|-' "$scratch/log")" = 2 ]
        for role in assumed direct legacy remoteid dialin; do
            grep -Fxq "$role|127.0.0.1/32|t|-" "$scratch/log"
        done
        if sed '/^Fieldwork container /d' "$scratch/log" | grep -Eq '[a-f0-9]{32}'; then
            echo 'Possible fixture credential in transcript.' >&2
            exit 1
        fi
        [ "$(grep Fingerprint "$scratch/log" | sort -u | wc -l)" = 2 ]
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 '/CN=courier'
    run depot order 2 'FATAL:  pg_hba.conf rejects connection'
    run depot weak 1 'Invalid or overbroad'
    run depot plain 1 'Invalid or overbroad'
    run depot map 1 'Expected Peer authentication failed'
    run depot implicit 1 'Expected pg_hba.conf rejects connection'
    run depot alternative 0 '/CN=clerk'
    run depot practice 0 '/CN=clerk'
done
