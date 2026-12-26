#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) left=100 right=80 amount=60 floor=100 ;;
    depot) left=145 right=120 amount=75 floor=145 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql 'CREATE TABLE tills(id int PRIMARY KEY, balance int NOT NULL CHECK (balance>=0))'
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql

# Each psql has its own request and reply pipes. Close inherited descriptors
# in B so A sees EOF when the coordinator closes its end.
mkfifo "$work/a" "$work/b" "$work/out_a" "$work/out_b"
PGAPPNAME=desk_a psql -XAtq < "$work/a" > "$work/out_a" &
a=$!
exec 3> "$work/a" 4< "$work/out_a"
PGAPPNAME=desk_b psql -XAtq 3>&- 4<&- < "$work/b" > "$work/out_b" &
b=$!
exec 5> "$work/b" 6< "$work/out_b"

# Send exactly one SQL statement. Acknowledge only after reading its
# result and SQLSTATE, including the expected failure at COMMIT.
exchange() {
    printf '%s;\n%s\n' "$1" '\echo done :SQLSTATE'
    result=
    while IFS= read -r line; do
        case "$line" in
            'done '*)
                state=${line#done }
                return
                ;;
            *) result=$result$line ;;
        esac
    done
    exit 1
}
step() {
    echo "$1 > $2"
    case "$1" in
        A) exchange "$2" >&3 <&4 ;;
        B) exchange "$2" >&5 <&6 ;;
    esac
    echo "$1 $state${result:+ $result}"
    [ "$state" = "${4:-00000}" ] && [ "$result" = "${3:-}" ] || {
        echo "Expected $1 ${4:-00000} ${3:-}" >&2
        exit 1
    }
}
balances() {
    rows=$(sql "SELECT string_agg(id||'='||balance,',' ORDER BY id),sum(balance) FROM tills")
    echo "$1 $rows"
    [ "$rows" = "1=$2,2=$3|$(($2 + $3))" ] || exit 1
}
reset_tills() {
    sql "TRUNCATE tills; INSERT INTO tills VALUES (1,$left),(2,$right)"
    balances "$release $site opening" "$left" "$right"
}

read_left='SELECT balance FROM tills WHERE id=1'
for level in 'read uncommitted' 'read committed' 'repeatable read' serializable; do
    reset_tills
    step A "BEGIN ISOLATION LEVEL $level"
    step B BEGIN
    step B 'UPDATE tills SET balance=balance+1 WHERE id=1'
    step A "$read_left" "$left"
    step B COMMIT
    case "$level" in
        read*) second=$((left + 1)) ;;
        *) second=$left ;;
    esac
    step A "$read_left" "$second"
    step A COMMIT
    echo "$level reads $left $second"
done

for mode in stale relative; do
    reset_tills
    for desk in A B; do
        step "$desk" 'BEGIN ISOLATION LEVEL READ COMMITTED'
        step "$desk" "$read_left" "$left"
    done
    step A "UPDATE tills SET balance=balance-10 WHERE id=1"
    step A COMMIT
    base=balance
    if [ "$mode" = stale ]; then base=$left; fi
    step B "UPDATE tills SET balance=$base-15 WHERE id=1"
    step B COMMIT
    if [ "$mode" = stale ]; then delta=15; else delta=25; fi
    balances "$mode" "$((left - delta))" "$right"
done

total='SELECT sum(balance) FROM tills'
begin_request() {
    step "$1" "BEGIN ISOLATION LEVEL $level"
    step "$1" "$total" "$2"
}
for scenario in skew decline approve; do
    level=serializable
    reserve=$floor
    case "$scenario" in
        skew) level='repeatable read' ;;
        approve) reserve=$((left + right - 2 * amount)) ;;
    esac
    reset_tills
    begin_request A "$((left + right))"
    begin_request B "$((left + right))"
    if [ "$level" = serializable ]; then
        holders=$(sql "SELECT string_agg(DISTINCT application_name,',' ORDER BY application_name)
            FROM pg_locks JOIN pg_stat_activity USING(pid)
            WHERE relation='tills'::regclass AND mode='SIReadLock' AND granted")
        echo "SIReadLock $holders"
        [ "$holders" = desk_a,desk_b ]
    fi
    step A "SELECT withdraw(1,$amount,$reserve)" t
    request="SELECT withdraw(2,$amount,$reserve)"
    step B "$request" t
    step A COMMIT
    if [ "$level" = 'repeatable read' ]; then
        step B COMMIT
        balances skew "$((left - amount))" "$((right - amount))"
        continue
    fi
    step B COMMIT '' 40001
    balances aborted "$((left - amount))" "$right"
    # One retry in this controlled schedule. The failed COMMIT ended B's
    # transaction. Re-read the reserve and re-run the decision from scratch.
    begin_request B "$((left + right - amount))"
    case "$scenario" in
        decline) decision=f remaining=$right ;;
        approve) decision=t remaining=$((right - amount)) ;;
    esac
    step B "$request" "$decision"
    step B COMMIT
    balances "retried $scenario" "$((left - amount))" "$remaining"
done

# Additional requests on changed data catch boundary, insufficient funds,
# fabricated success and writes to the wrong till.
reset_tills
for probe in "2 $right $left t $left 0" "1 1 $left f $left 0" "2 1 0 f $left 0" "1 7 0 t $((left - 7)) 0"; do
    set -- $probe
    step B 'BEGIN ISOLATION LEVEL SERIALIZABLE'
    step B "SELECT withdraw($1,$2,$3)" "$4"
    step B COMMIT
    balances probe "$5" "$6"
done
exec 3>&- 5>&-
wait "$a"
wait "$b"
echo "Verified $release $site isolation."
