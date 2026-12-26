# Which docks and products are close enough?

Dispatch offers delivery within 1 km. The catalog recommends ten similar products. A missing dock breaks the delivery
promise. Merchandising can tolerate a few missed neighbors if the query stays within budget. Predict which distances
need exact comparisons, then choose a search effort and defend your decision on both releases.

## Prepare the optional packages

Cache the two Linux amd64 PostgreSQL images as in the [backup rehearsal](operations.md#losing-the-order-server). From
the repository root, download the [pinned packages](spatial.sha256) for Debian trixie. Reuse another directory by
exporting `SPATIAL_PACKAGES`. For retired URLs, use Debian or PGDG archives and require the same hashes.

```sh
(
    set -e
    mkdir -p .spatial
    while read -r hash url; do
        file=.spatial/${url##*/}
        curl -fsSL "$url" -o "$file"
        echo "$hash  $file" | sha256sum -c -
    done < fieldwork/spatial.sha256
)
```

The [runner](spatial.sh) checks the copies for the selected major, unpacks them as postgres alongside a relocated server
in 256 MiB of temporary executable storage and creates PostGIS 3.7.1 and vector 0.8.7 in a fresh database. Only the
geometry and geography workload is provisioned. The separate raster and SFCGAL extensions need more libraries. Read the
startup line for GEOS 3.15.1 and the PROJ 9.6.0 runtime with local projection data. The network is disabled. Each run
has a 90-second deadline and discards its cluster and packages on exit.

## Check the delivery radius

Use longitude first, then latitude. From (10, 60), predict the eligible IDs among dock 1 at (10.01, 60) and dock 2 at
(10.02, 60). A further 10,000 docks lie at latitude 40. Which dock would a Web Mercator distance exclude incorrectly?

```sql
SELECT id FROM docks
WHERE ST_DWithin(location, ST_Point(10,60,4326)::geography, 1000);
```

Compare the three values in the run. EPSG:4326 geometry gives 0.01 degrees to dock 1. The geography distance is about
558 metres. Transforming both endpoints to EPSG:3857 yields about 1,113 map metres because of scale distortion at this
latitude. Use ST_Transform to convert coordinates. ST_SetSRID only labels them. Check the round trip, the mixed-SRID
error and the single eligible ID. An executed GiST scan on dock_radius must find candidates. The ST_DWithin predicate
checks the radius against those candidates.

## Measure the recommendations

Run a baseline and change the middle number, hnsw.ef_search, the search candidate list size (1–1000).

```sh
./fieldwork/run.sh spatial 17.12 120 standard
./fieldwork/run.sh spatial 18.7 120 standard
```

The fixture seeds 6,000 16-dimensional product vectors and holds out 20 query vectors. For each probe, order by
`embedding <-> query_vector LIMIT 10` for Euclidean distance. Before creating the HNSW index, require an executed scan
of all 6,000 rows. Repeat with vector_l2_ops and verify that product_l2 runs for every query. A high effort can cause a
sequential plan on this small table. That fails the path check even with perfect recall.

Read each method line as method, probes, minimum returned count and p95 milliseconds. Each EXPLAIN ANALYZE warms the
query before one timed server-side execution including dynamic planning and array construction. The discrete p95 is the
19th fastest of 20 times. Divide the sum of per-probe ID intersections by 200 for recall@10. Short results lose credit.
Check the main fork size of product_l2 in bytes. The exact baseline uses no additional vector index.

| Budget   | Minimum recall@10 | Maximum approximate p95 | Maximum index size |
| -------- | ----------------- | ----------------------- | ------------------ |
| standard | 95%               | 20 ms                   | 8 MiB              |
| rush     | 95%               | 0.001 ms                | 8 MiB              |
| compact  | 95%               | 20 ms                   | 64 KiB             |

Try effort 80, then 2. Keep effort 120 and try rush and compact separately. The last three experiments should exit 1.
Identify the failing measure each time. Explain why raising effort cannot shrink the existing index, and when an
exhaustive scan would meet the product requirement. Submit the release, spatial evidence, both method lines, recall,
index bytes, decision and a changed effort. Expect graph construction and timings to vary. Repeat under representative
load before applying a decision beyond this warm, single-session fixture.
