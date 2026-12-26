#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) units=12 bad=-1 ;;
    depot) units=307 bad=-92 ;;
    *) exit 2 ;;
esac

check() {
    observed=$(sql "$2")
    echo "$1 $observed"
    [ "$observed" = "$3" ] || {
        echo "Expected $1 $3" >&2
        exit 1
    }
}
reject() {
    if psql -XAtq -U "$1" -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$2" > "$work/error" 2>&1; then
        echo "Unexpected success for $1: $2" >&2
        exit 1
    fi
    head -1 "$work/error"
    grep -Eq "^ERROR: +$3: .*$4" "$work/error"
}
check version "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql "CREATE EXTENSION pltcl; CREATE EXTENSION plperl; CREATE EXTENSION plpython3u;
     CREATE ROLE maker LOGIN; CREATE SCHEMA AUTHORIZATION maker;
     CREATE ROLE clerk LOGIN; CREATE ROLE visitor LOGIN;
     CREATE TABLE charges(lang text, units int, cents bigint);
     GRANT INSERT ON charges TO clerk"
check trust "SELECT string_agg(lanname||'='||lanpltrusted,',' ORDER BY lanname)
    FROM pg_language WHERE lanname IN ('plpgsql','pltcl','plperl','plpython3u')" \
    'plperl=true,plpgsql=true,plpython3u=false,pltcl=true'
# Same harmless file, different checks by SQL and the interpreters.
printf sample > /tmp/token
for lang in plpgsql pltcl plperl plpython3u; do
    case "$lang" in
        plpgsql) body='BEGIN RETURN pg_read_file($q$/tmp/token$q$); END' ;;
        pltcl) body='return [read [open /tmp/token]]' ;;
        plperl) body='open my $fh, "<", "/tmp/token"; return scalar <$fh>;' ;;
        plpython3u) body='return open("/tmp/token").read()' ;;
    esac
    create="CREATE FUNCTION maker.probe() RETURNS text LANGUAGE $lang AS '$body'"
    echo "maker $lang"
    if [ "$lang" = plpython3u ]; then
        reject maker "$create" 42501 'permission denied for language'
        sql "$create"
        check file "SET ROLE maker; SELECT maker.probe()" sample
    else
        sql "REVOKE USAGE ON LANGUAGE $lang FROM PUBLIC"
        reject maker "$create" 42501 'permission denied for language'
        sql "GRANT USAGE ON LANGUAGE $lang TO maker"
        # Perl's validator rejects open at definition, before a call can run.
        if [ "$lang" = plperl ]; then
            reject maker "$create" 42601 'trapped by operation mask'
            create="CREATE FUNCTION maker.probe() RETURNS text LANGUAGE plperl AS 'return 1;'"
        fi
        sql "SET ROLE maker; $create"
        case "$lang" in
            plpgsql) reject maker 'SELECT maker.probe()' 42501 'permission denied' ;;
            pltcl) reject maker 'SELECT maker.probe()' 38000 'invalid command name' ;;
        esac
        sql "GRANT USAGE ON LANGUAGE $lang TO PUBLIC"
    fi
    sql "DROP FUNCTION maker.probe()"
done
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
check opening 'SELECT count(*) FROM charges' 0
for lang in plpgsql pltcl plperl plpython3u; do
    fn=charge_$lang
    echo "$site $fn units=$units invalid=$bad"
    check contract "SELECT lanname, prorettype::regtype, prosecdef, proisstrict, proretset
        FROM pg_proc JOIN pg_language ON prolang=pg_language.oid
        WHERE pg_proc.oid='public.$fn(integer)'::regprocedure" "$lang|bigint|f|f|f"
    check access "SELECT has_function_privilege('clerk','public.$fn(integer)','EXECUTE'),
        has_function_privilege('maker','public.$fn(integer)','EXECUTE')" 't|f'
    reject visitor "SELECT public.$fn(1)" 42501 'permission denied for function'
    case "$lang" in
        plpgsql) state=P0001 ;;
        pltcl | plperl) state=38000 ;;
        plpython3u) state=XX000 ;;
    esac
    reject clerk "INSERT INTO charges VALUES ('$lang',$bad,public.$fn($bad))" "$state" 'negative units'
    sql "SET ROLE clerk; INSERT INTO charges SELECT '$lang',n,public.$fn(n)
        FROM (VALUES (NULL::int),(0),($units),(2147483647)) input(n)"
    check receipts "SELECT string_agg(c::text,',' ORDER BY units NULLS FIRST)
        FROM charges c WHERE lang='$lang'" \
        "($lang,,),($lang,0,7),($lang,$units,$((units * 100 + 7))),($lang,2147483647,214748364707)"
done
check closing 'SELECT count(*) FROM charges' 16
echo "Verified $release $site languages."
