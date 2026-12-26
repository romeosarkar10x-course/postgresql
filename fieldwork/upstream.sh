#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
[ "$#" = 2 ] || exit 2
case "$1" in 17.12 | 18.7) ;; *) exit 2 ;; esac
prefix=$PWD/.debug/$1/opt/course
[ -x "$prefix/bin/postgres" ] || {
    echo 'First run sh fieldwork/build-pgxs.sh ARCHIVE_DIRECTORY' >&2
    exit 2
}
limit=${DRILL_TIMEOUT:-300}
case "$limit" in
    [1-9] | [1-9][0-9] | [12][0-9][0-9] | 300) ;;
    *) exit 2 ;;
esac
exec env -i PATH="$prefix/bin:/usr/bin:/usr/bin/core_perl:/bin" LD_LIBRARY_PATH="$prefix/lib" LC_ALL=C GIT_CONFIG_NOSYSTEM=1 \
    timeout -k 20 "$limit" prlimit --cpu=120 --as=2147483648 --fsize=134217728 --core=0 \
    sh -eu -s -- "$1" "$prefix" "$(realpath "$2")" << 'LAB'
release=$1
prefix=$2
[ "$(postgres --version)" = "postgres (PostgreSQL) $release-course" ]
scratch=$(mktemp -d /tmp/ledger-upstream.XXXXXXXX)
export HOME=$scratch TMPDIR=$scratch PGHOST=$scratch PGDATA=$scratch/data PGDATABASE=postgres PGUSER=dispatcher
cleanup() {
    trap '' HUP INT TERM
    if [ -f "$PGDATA/postmaster.pid" ]; then pg_ctl -t 10 -m immediate -w stop; fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
echo "Private workspace $$ $scratch"
archive=postgresql-$release.tar.bz2
cp "$3/$archive" "$scratch/"
grep -F "  $archive" manual/SHA256SUMS > "$scratch/checksums"
cd "$scratch"
sha256sum -c checksums
tar -xjf "$archive"
cd "postgresql-$release"
git init -q
client=src/bin/pg_config
source=$client/pg_config.c
test=$client/t/002_bindir.pl
docs=doc/src/sgml
page=$docs/ref/pg_config-ref.sgml
git add "$source" "$page"
git grep -n BINDIR -- "$source"

./configure --prefix="$scratch/stage" --without-icu --without-zlib --without-readline --enable-nls=de \
    CFLAGS=-O0 > "$scratch/configure.log" || { tail "$scratch/configure.log"; exit 1; }
make -s -j4 -C src/backend generated-headers
export PATH="$scratch/stage/bin:$PATH"
cat > "$test" <<'PERL'
use strict;
use warnings FATAL => 'all';
use Test::More;

my ($bindir) = grep { /^BINDIR = / } `pg_config`;
is($?, 0, 'read all settings');
like($bindir, qr/^BINDIR = .+/, 'found BINDIR');
$bindir =~ s/^BINDIR = //;
my $actual = `pg_config --bindir`;
is($?, 0, 'read one setting');
is($actual, $bindir, 'single option agrees with BINDIR');
done_testing();
PERL
build_client() {
    make -s -j4 -C "$client" install
    [ "$(pg_config --version)" = "PostgreSQL $release" ]
}
build_client
prove -v "$test"
# Stage a synthetic regression as the review base.
sed -i 's/{"--bindir", "BINDIR"}/{"--bindir", "LIBDIR"}/' "$source"
git add "$source"
build_client
if prove -v "$test" > "$scratch/red" 2>&1; then exit 1; fi
cat "$scratch/red"
grep -q '^not ok 4 - single option agrees with BINDIR' "$scratch/red"
[ "$(pg_config --bindir)" = "$(pg_config --libdir)" ]

sed -i 's/{"--bindir", "LIBDIR"}/{"--bindir", "BINDIR"}/' "$source"
sed -i '/where the <filename>pg_config<\/filename> program resides\./a\       This option reports the <literal>BINDIR</literal> value. See also <xref linkend="app-psql"/>.' "$page"
git add -N "$test"
git diff --check
git diff > "$scratch/review.patch"
cat "$scratch/review.patch"
git restore "$source" "$page"
git rm -fq "$test"
git apply --check "$scratch/review.patch"
git apply "$scratch/review.patch"
build_client
prove -v "$test"
msgfmt --check -o /dev/null "$client/po/de.po"
LC_ALL=en_US.UTF-8 LANGUAGE=de pg_config --help > "$scratch/help"
grep '^Optionen:' "$scratch/help"
make -s -C "$docs" check postgres.html
html=$docs/postgres.html
grep -q 'This option reports the .*BINDIR.*href="#APP-PSQL"' "$html"
grep -q 'id="APP-PSQL"' "$html"
grep -q 'id="GLOSSARY-WAL".*Write-ahead log' "$html"
grep -q 'href="#WAL".*>Write-Ahead Log</a>' "$html"
grep -q 'id="WAL"' "$html"

for mode in always never; do
    if PG_COLOR=$mode psql -X -h "$scratch/missing" 2> "$scratch/$mode"; then exit 1; fi
    grep -q 'error:' "$scratch/$mode"
done
escape=$(printf '\033')
grep -q "$escape" "$scratch/always"
if grep -q "$escape" "$scratch/never"; then exit 1; fi

initdb --no-sync --no-locale -A trust -U "$PGUSER" > /dev/null
cat >> "$PGDATA/postgresql.conf" <<CONF
unix_socket_directories = '$scratch'
listen_addresses = ''
shared_buffers = '32MB'
max_connections = 12
temp_file_limit = '16MB'
max_wal_size = '64MB'
min_wal_size = '32MB'
CONF
pg_ctl -l "$scratch/server.log" -w start || { cat "$scratch/server.log"; exit 1; }
[ "$(psql -XAtqc 'SHOW data_directory')" = "$PGDATA" ]
drivers=$prefix/lib/postgresql/pgxs/src/test
for suite in regress:boolean isolation:deadlock-simple; do
    dir=${suite%:*}
    driver=pg_regress
    if [ "$dir" = isolation ]; then driver=pg_isolation_regress; fi
    (cd "src/test/$dir" && "$drivers/$dir/$driver" --bindir="$prefix/bin" --host="$PGHOST" \
        --user="$PGUSER" "${suite#*:}") || { cat "src/test/$dir/regression.diffs"; exit 1; }
done
echo "Verified $release upstream."
LAB
