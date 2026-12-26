#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) rows=12000 buckets=8 ;;
    depot) rows=18000 buckets=13 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site rows=$rows buckets=$buckets"
sql "CREATE EXTENSION pageinspect;
     CREATE EXTENSION amcheck;
     CREATE TABLE tickets(id integer) WITH (autovacuum_enabled=false);
     CREATE TABLE queues(id integer, lane integer) WITH (autovacuum_enabled=false);
     INSERT INTO tickets SELECT 2*i FROM generate_series(1,$rows) g(i);
     INSERT INTO queues SELECT id,id%$buckets FROM tickets;
     CREATE INDEX dense ON tickets(id) WITH (fillfactor=90);
     CREATE INDEX roomy ON tickets(id) WITH (fillfactor=60);
     CREATE INDEX packed ON queues(lane) WITH (deduplicate_items=on);
     CREATE INDEX plain ON queues(lane) WITH (deduplicate_items=off);
     CREATE VIEW trees(idx) AS VALUES ('dense'),('roomy'),('packed'),('plain')"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
sql "CREATE VIEW pages AS
     SELECT idx,p.* FROM trees
     CROSS JOIN LATERAL generate_series(1,pg_relation_size(idx::regclass)/current_setting('block_size')::int-1) b(n)
     CROSS JOIN LATERAL bt_page_stats(idx,n) p;
     CREATE VIEW leaves AS
     SELECT idx,blkno,btpo_prev AS prev,btpo_next AS nxt,free_size FROM pages WHERE type='l';
     CREATE VIEW entries AS
     SELECT idx,blkno,itemoffset,htid,tids FROM leaves
     CROSS JOIN LATERAL bt_page_items(idx,blkno)
     WHERE nxt=0 OR itemoffset>1;
     CREATE TABLE samples(stage text,idx text,height int,leaf_count int,free_bytes bigint,lists bigint,posted bigint)"
check() {
    [ "$(sql "SELECT ($1) IS TRUE")" = t ] || {
        echo "$2"
        exit 1
    }
}
sample() {
    echo "$1 index|block|left|right|free_bytes"
    sql 'SELECT * FROM leaves ORDER BY idx,blkno'
    check "NOT EXISTS (WITH actual AS (SELECT idx,blkno,prev,nxt,free_size FROM links)
           (TABLE actual EXCEPT ALL TABLE leaves) UNION ALL (TABLE leaves EXCEPT ALL TABLE actual))" \
        'Expected every current leaf, both sibling links and free bytes.'
    check "NOT EXISTS (WITH actual AS (SELECT idx,blkno,itemoffset,tids FROM postings),
                            expected AS (SELECT idx,blkno,itemoffset,tids FROM entries WHERE tids IS NOT NULL)
           (TABLE actual EXCEPT ALL TABLE expected) UNION ALL (TABLE expected EXCEPT ALL TABLE actual))" \
        'Expected each posting list with its complete ordered TID array.'
    # Walk from the left edge, requiring a reciprocal link on every step.
    check "(WITH RECURSIVE chain AS (
              SELECT * FROM leaves WHERE prev=0
              UNION
              SELECT l.* FROM chain c JOIN leaves l ON l.idx=c.idx AND l.blkno=c.nxt AND l.prev=c.blkno)
            SELECT count(*)=(SELECT count(*) FROM leaves) AND count(DISTINCT idx)=4
                   AND count(*) FILTER (WHERE prev=0)=4 AND count(*) FILTER (WHERE nxt=0)=4 FROM chain)" \
        'Broken leaf chain.'
    sql "SELECT bt_index_parent_check(idx::regclass,true,true) FROM trees" > /dev/null
    check "(SELECT count(*)=4 FROM trees CROSS JOIN LATERAL bt_metap(idx) m
            JOIN pages p ON p.idx=trees.idx AND p.blkno=m.root AND p.btpo_level=m.level WHERE p.type='r')" \
        'Root mismatch.'
    check "NOT EXISTS (WITH actual AS (SELECT idx,unnest(coalesce(tids,ARRAY[htid])) FROM entries),
           expected AS (SELECT idx,tickets.ctid FROM tickets CROSS JOIN trees WHERE idx IN ('dense','roomy')
                        UNION ALL SELECT idx,queues.ctid FROM queues CROSS JOIN trees WHERE idx IN ('packed','plain'))
           (TABLE actual EXCEPT ALL TABLE expected) UNION ALL (TABLE expected EXCEPT ALL TABLE actual))" \
        'Expected one index reference per live heap row.'
    check "NOT EXISTS (WITH expected AS ($2)
           (TABLE expected EXCEPT ALL TABLE tickets) UNION ALL (TABLE tickets EXCEPT ALL TABLE expected)
           ) AND NOT EXISTS (WITH expected AS ($2), lanes AS (SELECT id,id%$buckets FROM expected)
           (TABLE lanes EXCEPT ALL TABLE queues) UNION ALL (TABLE queues EXCEPT ALL TABLE lanes))" \
        'Logical rows differ from the manifest.'
    echo 'stage|index|height|leaves|free_bytes|posting_lists|posted_tids'
    sql "INSERT INTO samples
         SELECT '$1',idx,level+1,leaf_count,free_bytes,lists,posted FROM
           (SELECT idx,count(*) leaf_count,sum(free_size) free_bytes FROM leaves GROUP BY idx) l
         JOIN (SELECT idx,count(tids) lists,coalesce(sum(cardinality(tids)),0) posted FROM entries GROUP BY idx) e USING(idx)
         CROSS JOIN LATERAL bt_metap(idx) ORDER BY idx RETURNING *"
    sql "SELECT idx,blkno,itemoffset,cardinality(tids),tids[1:3] FROM entries
         WHERE tids IS NOT NULL ORDER BY idx,blkno,itemoffset LIMIT 2"
    check "(SELECT bool_and(CASE WHEN idx='packed' THEN lists>0 AND posted>=2*lists ELSE lists=0 END)
            AND max(leaf_count) FILTER (WHERE idx='packed')<max(leaf_count) FILTER (WHERE idx='plain')
            FROM samples WHERE stage='$1')" 'Expected deduplication only on packed.'
    echo "$1 verified rows, heap TIDs, links, roots and amcheck"
}
initial="SELECT 2*i AS id FROM generate_series(1,$rows) g(i)"
added="SELECT 8*i-1 AS id FROM generate_series(1,$rows/4) g(i)"
sample built "$initial"
sql "INSERT INTO tickets $added;
     INSERT INTO queues SELECT id,id%$buckets FROM ($added) a;
     DELETE FROM tickets WHERE id%10=0;
     DELETE FROM queues WHERE id%10=0"
sql 'VACUUM (INDEX_CLEANUP ON) tickets,queues'
sample churned "SELECT id FROM ($initial UNION ALL $added) manifest WHERE id%10<>0"
check "(SELECT d.leaf_count<r.leaf_count AND d.free_bytes<r.free_bytes
               AND dc.leaf_count>d.leaf_count AND dc.leaf_count-d.leaf_count>rc.leaf_count-r.leaf_count
        FROM samples d,samples r,samples dc,samples rc
        WHERE d.idx='dense' AND r.idx='roomy' AND dc.idx='dense' AND rc.idx='roomy'
        AND d.stage='built' AND r.stage='built' AND dc.stage='churned' AND rc.stage='churned')" \
    'Expected more initial slack and fewer new leaves at fillfactor 60.'
echo "Verified $release $site btree."
