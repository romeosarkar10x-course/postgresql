#!/bin/sh
# Initialize and query a fresh, offline cluster as the image's postgres user.
set -eu
image=$(sh "$(dirname "$0")/postgres-image.sh" "$1")
docker run --rm -i --pull=never --network=none --platform=linux/amd64 --user=postgres --entrypoint=sh "$image" -ec '
    export PGDATA=/tmp/cluster
    initdb --no-sync --locale=C --encoding=UTF8 >/dev/null
    pg_ctl -o "-k /tmp -c listen_addresses=" -l /tmp/server.log start >/dev/null
    psql -X -h /tmp -At -F "$(printf "\t")" -v ON_ERROR_STOP=1 postgres
    pg_ctl -m fast stop >/dev/null
' << 'SQL'
-- Read a freshly initialized cluster. Keep SQL identities free of OIDs.
SELECT 'release', current_setting('server_version_num'), '';
SELECT 'function', p.oid::regprocedure::text, pg_get_function_result(p.oid)
FROM pg_proc p WHERE pronamespace = 'pg_catalog'::regnamespace;
SELECT 'operator', o.oid::regoperator::text, oprresult::regtype::text
FROM pg_operator o WHERE oprnamespace = 'pg_catalog'::regnamespace;
SELECT 'cast', castsource::regtype || ' AS ' || casttarget::regtype,
       castcontext::text || '/'::text || castmethod::text
FROM pg_cast;
SELECT 'type', t.oid::regtype::text, typname
FROM pg_type t WHERE typnamespace = 'pg_catalog'::regnamespace
  AND typtype <> 'c' AND NOT EXISTS (SELECT FROM pg_type b WHERE b.typarray = t.oid);
SELECT 'setting', name, vartype FROM pg_settings;
SELECT CASE relkind WHEN 'v' THEN 'view' ELSE 'catalog' END, relname, nspname
FROM pg_class JOIN pg_namespace ON relnamespace = pg_namespace.oid
WHERE nspname IN ('pg_catalog', 'information_schema') AND relkind IN ('r', 'v');
SQL
