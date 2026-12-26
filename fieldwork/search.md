# Find a dispatch notice

A clerk enters `marke` looking for an English market notice. Should the desk silently include approximate matches?
Predict which rows each method will retrieve for `market`, `marke` and `red market`. Which row should rank first? Then
compare the Spanish phrases `barco de carga` and `barco carga`.

## Harbour walkthrough

The [runner](search.sh) loads `pg_trgm` and a UTF-8 table called `notices`. Keep the original columns and data intact.
Another 3,000 English receipts numbered 1 to 3000 give the two indexes some vocabulary. They are irrelevant to every
test search.

| id (integer) | lang (regconfig) | body (text)                |
| ------------ | ---------------- | -------------------------- |
| 1            | english          | the red market             |
| 2            | english          | red markets and red market |
| 3            | english          | red and marker             |
| 4            | english          | red marker                 |
| 5            | spanish          | barcos de carga            |
| 6            | spanish          | barcos carga               |
| 7            | spanish          | red market                 |
| 8            | english          | barcos de carga            |

The desk treats the language tag as authoritative, even on rows 7 and 8. Only 1 and 2 are relevant to the clerk's
initial request. The Spanish desk wants row 5 for the first phrase and 6 for the shorter one.

Add a maintained `doc` vector with positions. Index the vector and raw body separately with GIN. Implement the two
functions below. Both must filter by language. Return phrase hits by descending cover density score, breaking ties by
ascending ID. Highlight matching words in the complete original sentence. Return approximate matches as a set of IDs
using word similarity with the lab's threshold of 0.6.

Cache both images once. Run trusted SQL only. Each invocation starts a new offline cluster.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-search.sql << 'SQL'
ALTER TABLE notices ADD COLUMN doc tsvector
    GENERATED ALWAYS AS (to_tsvector(lang,body)) STORED;
CREATE INDEX ON notices USING gin (doc);
CREATE INDEX ON notices USING gin (body gin_trgm_ops);
CREATE FUNCTION lookup(regconfig,text) RETURNS TABLE(id int, score real, excerpt text)
LANGUAGE sql STABLE AS $$
    SELECT id, ts_rank_cd(doc,q), ts_headline(lang,body,q,'HighlightAll=true')
    FROM notices CROSS JOIN phraseto_tsquery($1,$2) q
    WHERE lang=$1 AND doc @@ q
    ORDER BY 2 DESC, id
$$;
CREATE FUNCTION fuzzy(regconfig,text) RETURNS TABLE(id int)
LANGUAGE sql STABLE AS $$
    SELECT id FROM notices WHERE lang=$1 AND $2 <% body
$$;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh search "$pin" harbour harbour-search.sql
done
```

## Follow a word through the search

Read the `ts_debug` rows alongside the vectors. Both configurations use the default parser. It recognizes `markets` as
an `asciiword`. The English configuration maps that token type to the `english_stem` dictionary, which reduces both
forms to `market`. The vector records this lexeme once at positions 2 and 5 in row 2. The dictionary recognizes `and`
but emits no lexemes. The next word keeps its original position. The Spanish stemmer reduces `barcos` to `barc`. Compare
rows 5 and 8 to see why the configuration matters.

`phraseto_tsquery` processes the input under the same configuration. An all-stop-word request such as `the and` makes an
empty query with zero hits. In Spanish, `de` leaves a gap. The query `'barc' <2> 'carg'` needs a distance of two
positions, while `<->` requires adjacent positions. The gap can contain any word. Try replacing `phraseto_tsquery` with
`plainto_tsquery`. Explain why requiring both terms loses information about distance and can change the score.

`@@` selects matches. GIN stores lexemes and row references. Phrase positions need a heap recheck. `ts_rank_cd` uses the
positions to score matching spans. Two occurrences in row 2 earn 0.2 for `market` against 0.1 for row 1. `ts_headline`
marks the original `markets` as well as `market`. Treat the marked text as untrusted if displaying user content in a
browser.

## Measure the tradeoff

The trigram operator `<%` looks for a similar stretch of the body's ordered trigrams. Try `%` instead. Comparing the
entire notice to one word penalizes surrounding text. At this threshold, `marke` also matches `marker`. Precision is
relevant hits divided by returned hits. The intended labels stay the same for both spellings.

| Query  | Full text hits | Full text precision | Trigram hits | Trigram precision |
| ------ | -------------- | ------------------- | ------------ | ----------------- |
| market | 2, 1           | 2/2                 | 1, 2, 3, 4   | 2/4               |
| marke  | none           | undefined           | 1, 2, 3, 4   | 2/4               |

Compare the main-fork bytes printed for both indexes on this same corpus. The runner discourages sequential scans to
check each index condition on a short probe. The plans demonstrate available access paths. The sizes exclude the stored
vector in the heap. How would longer notices and more distinct words change your deployment decision?

The runner then corrects row 3 to `red and market` and retags rows 1 and 8 as Spanish. Predict the new results before
reading the second set of scores. English market hits should become 2 and 3. Only row 3 matches `red and market`.
Trigram precision rises to 2/3. Spanish `barco de carga` now finds 5 and 8. A one-time backfill leaves stale positions
and stems. A stored generated column recomputes them on change.

## Depot practice

Close the walkthrough. Write `depot-search.sql` against the same interface. The desk now handles packers, packets and
trains. Predict results for `packer`, `packe`, `red and packer` and `tren de carga` before and after the corrections.
Implement the design from scratch. Reproduce one failed design and repair it.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh search "$pin" depot depot-search.sql
done
```

Save the release, site, SQL, commands, predictions, failure, before and after rows, scores, highlights, precision and
byte counts. Record the printed container name and confirm `docker ps -aq --filter "name=^/NAME$"` returns nothing after
substituting that name. Rerun to reset. Explain one parser and dictionary decision, one changed phrase result and one
false positive. Recommend when to offer approximate matches, citing both the labels and measured storage.
