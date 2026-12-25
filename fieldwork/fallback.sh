#!/bin/bash
# One checkout client, no other writers or open application transactions.
# Each request reconnects. A production fence also needs to drain existing writers.
set -euo pipefail
if [[ ${MIGRATION_DRILL:-} != disposable || ${PGUSER:-} != postgres || -z ${PGPASSWORD:-} ]]; then
    echo 'Run fallback only inside the disposable transfer client.' >&2
    exit 2
fi
rows=${DRILL_ROWS:-}
if [[ ! $rows =~ ^[1-9][0-9]{3,5}$ ]] || ((rows > 500000)); then
    echo 'Choose DRILL_ROWS from 1000 to 500000.' >&2
    exit 2
fi
cd /work
umask 077
export LC_ALL=C PGCONNECT_TIMEOUT=5

admin() {
    psql -XqAtw -h "$1" -d checkout -v ON_ERROR_STOP=1 -v VERBOSITY=verbose "${@:2}"
}
app() {
    psql -XqAtw -h "$1" -U checkout_app -d checkout -v ON_ERROR_STOP=1 -v VERBOSITY=verbose "${@:2}"
}
fence() {
    admin "$1" -c 'REVOKE INSERT ON public.orders FROM checkout_app; REVOKE USAGE ON SEQUENCE public.orders_id_seq FROM checkout_app;'
}
open_writes() {
    admin "$1" -c 'GRANT INSERT ON public.orders TO checkout_app; GRANT USAGE ON SEQUENCE public.orders_id_seq TO checkout_app;'
}
deny_stale_writer() {
    if app "$1" -c "INSERT INTO public.orders(request_key,cents) VALUES ('stale-writer',1)" 2> fallback-denial; then
        echo "Unexpected write on $1" >&2
        exit 1
    fi
    grep -q '42501' fallback-denial
}
checkout() {
    # The application endpoint is a client-side routing decision.
    app "$route" -v key="$1" -v cents="$2" << 'SQL'
INSERT INTO public.orders(request_key,cents) VALUES (:'key',:cents)
ON CONFLICT (request_key) DO NOTHING;
SELECT id FROM public.orders WHERE request_key=:'key' AND cents=:cents;
SQL
}
fingerprint() {
    app "$1" -c 'COPY (SELECT id,request_key,cents FROM public.orders ORDER BY id) TO STDOUT' | sha256sum
}
capture_delta() {
    # The frozen baseline has contiguous IDs. Only new orders can be appended here.
    admin "$1" -c "COPY (SELECT id,request_key,cents FROM public.orders WHERE id>$2 ORDER BY id) TO STDOUT" > fallback-orders
    [[ $(wc -l < fallback-orders) == "$3" ]]
}
reconcile() {
    # Reject collisions on either unique key unless the entire incoming row matches.
    # Sequence restart is transactional. Neither endpoint accepts app writes here.
    admin "$1" -v probe="${2:-false}" << 'SQL'
BEGIN;
CREATE TEMP TABLE incoming(id bigint PRIMARY KEY, request_key text UNIQUE, cents integer) ON COMMIT DROP;
\copy incoming FROM 'fallback-orders'
\if :probe
-- Add a conflicting copy of a restored order to test all-or-nothing replay.
INSERT INTO incoming SELECT id,request_key,cents+1 FROM public.orders WHERE id=1;
\endif
INSERT INTO public.orders(id,request_key,cents) OVERRIDING SYSTEM VALUE
SELECT id,request_key,cents FROM incoming ON CONFLICT DO NOTHING;
DO $$
DECLARE next_id bigint;
BEGIN
    IF EXISTS (
        SELECT id,request_key,cents FROM incoming
        EXCEPT SELECT id,request_key,cents FROM public.orders
    ) THEN
        RAISE EXCEPTION 'Fallback order conflict' USING ERRCODE='P0001';
    END IF;
    SELECT max(id)+1 INTO next_id FROM public.orders;
    EXECUTE format('ALTER SEQUENCE public.orders_id_seq RESTART WITH %s',next_id);
END $$;
COMMIT;
SQL
}
compare_endpoints() {
    local original candidate
    original=$(fingerprint source)
    candidate=$(fingerprint destination)
    if [[ $original != "$candidate" ]]; then
        echo 'Checkout records differ. Refusing to switch writers.' >&2
        exit 1
    fi
}

# Abort a read-only rehearsal before the candidate ever accepts a write.
compare_endpoints
route=destination
[[ $(app "$route" -c 'SELECT count(*),min(id),max(id) FROM public.orders') == "$rows|1|$rows" ]]
deny_stale_writer destination
route=source
[[ $(checkout fallback-before 1250) == "$((rows + 1))" ]]
echo "Before cutover: rejected candidate write (42501), reconnected to source, committed order $((rows + 1))."

# Catch up that source order before routing any writes to the candidate.
fence source
deny_stale_writer source
capture_delta source "$rows" 1
reconcile destination
compare_endpoints
open_writes destination
route=destination
[[ $(checkout destination-first 770) == "$((rows + 2))" ]]
[[ $(checkout destination-second 960) == "$((rows + 3))" ]]
[[ $(app source -c 'SELECT count(*) FROM public.orders') == "$((rows + 1))" ]]
echo 'Cutover: source fenced, candidate caught up, two new destination orders committed.'

# A connection switch alone would now lose the two acknowledged requests.
fence destination
deny_stale_writer destination
capture_delta destination "$((rows + 1))" 2
if reconcile source true 2> fallback-conflict; then
    echo 'A conflicting order was accepted.' >&2
    exit 1
fi
grep -q 'P0001.*Fallback order conflict' fallback-conflict
[[ $(app source -c 'SELECT count(*) FROM public.orders') == "$((rows + 1))" ]]
reconcile source
reconcile source
compare_endpoints
echo 'Reconciliation: conflicting batch rolled back, two clean replays matched every order.'

open_writes source
route=source
[[ $(app "$route" -c "SELECT count(*),sum(cents) FROM public.orders WHERE request_key IN ('destination-first','destination-second')") == '2|1730' ]]
next=$((rows + 4))
[[ $(checkout fallback-after 1550) == "$next" ]]
[[ $(checkout fallback-after 1550) == "$next" ]]
[[ $(app "$route" -c "SELECT count(*),max(id),count(*) FILTER (WHERE request_key='fallback-after') FROM public.orders") == "$next|$next|1" ]]
deny_stale_writer destination
echo "After cutover: source serves both recovered orders, request retry produced one order (id=$next), stale destination write denied (42501)."
