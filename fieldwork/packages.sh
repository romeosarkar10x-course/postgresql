#!/bin/sh
set -eu
release=$1
lab_major=${release%.*}
bin=/stage/usr/lib/postgresql/$lab_major/bin
if [ "$(id -u)" = 0 ]; then
    [ "$PG_MAJOR" = "$lab_major" ] && [ "$(ls /sys/class/net)" = lo ] || exit 1
    awk '$2 == "/" && $4 ~ /^ro,/ { root=1 }
         $2 == "/stage" && $3 == "tmpfs" { stage=1 }
         END { exit !(root && stage) }' /proc/self/mounts
    cd /stage
    cp -a --no-preserve=ownership /etc /usr /bin /lib /lib64 /sbin .
    mkdir -p var/log var/cache dev proc run tmp
    cp -a --no-preserve=ownership /var/lib var/
    cp -a /var/cache/debconf var/cache/
    touch dev/null
    chmod 1777 tmp
    # Include docs and man pages so dpkg can verify every packaged file.
    rm etc/dpkg/dpkg.cfg.d/docker
    cp /packages/*.deb /packages/checksums tmp/
    (cd tmp && sha256sum -c checksums)
    export HOME=/ DEBIAN_FRONTEND=noninteractive LC_ALL=C
    pkg() { chroot /stage dpkg "$@"; }
    server=postgresql-$lab_major
    client=postgresql-client-$lab_major
    if [ "$lab_major" = 18 ]; then pkg --remove postgresql-18-jit; fi
    pkg --remove "$server" "$client"
    [ ! -e "$bin/postgres" ] && [ ! -e "$bin/psql" ] || exit 1
    echo 'No client or server in staged root'
    case "$2" in
        together) pkg -i tmp/*.deb ;;
        client-first)
            pkg -i tmp/"${client}"_*.deb
            [ -x "$bin/psql" ] && [ ! -e "$bin/postgres" ] || exit 1
            "$bin/psql" --version | grep -Fx "psql (PostgreSQL) $release (Debian $PG_VERSION)"
            echo 'Client installed without a server'
            pkg -i tmp/"${server}"_*.deb
            ;;
        server-first)
            if pkg -i tmp/"${server}"_*.deb > failure 2>&1; then exit 1; fi
            cat failure
            grep -qF "$server depends on $client" failure
            [ "$(dpkg-query --root=/stage -W -f='${Status}' "$server")" = 'install ok unpacked' ]
            echo "$server install ok unpacked"
            pkg -i tmp/"${client}"_*.deb
            pkg --configure "$server"
            ;;
        *) exit 2 ;;
    esac
    for package in "$server" "$client"; do
        state=$(dpkg-query --root=/stage -W -f='${Status} ${Version} ${Architecture}' "$package")
        echo "$package $state"
        [ "$state" = "install ok installed $PG_VERSION amd64" ]
    done
    pkg --verify "$server" "$client" > differences
    [ ! -s differences ] || {
        cat differences
        exit 1
    }
    cd /
    export HOME=/tmp
    # timeout has no CAP_KILL across the UID change. Keep its direct child
    # at the original UID so a deadline ends PID 1 and the entire container.
    trap 'exit 143' TERM
    gosu postgres sh /fieldwork/packages.sh "$release" &
    wait "$!"
    exit 0
fi

export PATH="$bin:/usr/bin:/bin"
for tool in psql postgres initdb pg_ctl; do
    [ "$(command -v "$tool")" = "$bin/$tool" ]
    "$tool" --version | grep -Fx "$tool (PostgreSQL) $release (Debian $PG_VERSION)"
done
. /fieldwork/cluster.sh
check_server() {
    [ "$(readlink "/proc/$(head -1 "$cluster/postmaster.pid")/exe")" = "$bin/postgres" ]
    [ "$(sql 'SHOW server_version')" = "$release (Debian $PG_VERSION)" ]
}
check_server
sql 'CREATE TABLE receipts(id int PRIMARY KEY); INSERT INTO receipts VALUES (42)'
pg_ctl -D "$cluster" -m fast -w restart -l "$work/log"
verify_copy
check_server
[ "$(sql 'TABLE receipts')" = 42 ]
pg_ctl -D "$cluster" -m fast -w stop
echo "Verified $bin/postgres $PG_VERSION after restart"
