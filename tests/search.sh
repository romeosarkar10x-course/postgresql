#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-search.sql << 'SQL'$/,/^SQL$/p" fieldwork/search.md | sed '1d;$d' > "$scratch/example"
sed 's/CREATE INDEX ON notices USING gin (doc)/CREATE INDEX "Notice Words" ON notices USING gin (doc)/;s/\$2 <% body/body %> $2/;s/ORDER BY 2 DESC/ORDER BY ts_rank_cd(doc,q) DESC/' "$scratch/example" > "$scratch/alternative"
sed 's/phraseto_tsquery/plainto_tsquery/' "$scratch/example" > "$scratch/phrase"
sed 's/ORDER BY 2 DESC/ORDER BY 2 ASC/' "$scratch/example" > "$scratch/rank"
sed 's/\$2 <% body/\$2 % body/' "$scratch/example" > "$scratch/whole"
sed '/gin_trgm_ops/d' "$scratch/example" > "$scratch/index"
sed '1,2c ALTER TABLE notices ADD COLUMN doc tsvector; UPDATE notices SET doc=to_tsvector(lang,body);' "$scratch/example" > "$scratch/stale"
sed "s/HighlightAll=true/StartSel=<i>,StopSel=<\/i>/" "$scratch/example" > "$scratch/headline"
sed "s/to_tsvector(lang,body)/to_tsvector('english',body)/" "$scratch/example" > "$scratch/language"
sed "s/WHERE lang=\$1 AND \$2/WHERE lang='english'::regconfig AND \$2/" "$scratch/example" > "$scratch/english"
cp "$scratch/example" "$scratch/changed"
echo 'DELETE FROM notices WHERE id=101;' >> "$scratch/changed"
run() {
    status=0
    ./fieldwork/run.sh search "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    if [ -z "$name" ] || [ -n "$(docker ps -aq --filter "name=^/$name$")" ] || [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        case "$1" in
            harbour) noun=market typo=marke plural=barcos stem=barc ;;
            depot) noun=packer typo=packe plural=trenes stem=tren ;;
        esac
        grep -Eq "asciiword +\| $plural +\| spanish_stem +\| \{$stem\}" "$scratch/log"
        grep -Eq "asciiword +\| ${noun}s +\| english_stem +\| \{$noun\}" "$scratch/log"
        grep -Eq 'asciiword +\| de +\| spanish_stem +\| \{\}' "$scratch/log"
        for op in tsvector_ops gin_trgm_ops; do
            grep -Eq "$op bytes [1-9][0-9]* condition " "$scratch/log"
        done
        grep -Fq "before row 2 score 0.2 headline red <b>${noun}s</b>" "$scratch/log"
        grep -Fq "before fts [$noun] hits {2,1} relevant 2 precision 1.000" "$scratch/log"
        grep -Fq "before fts [$typo] hits {} relevant 0 precision undefined" "$scratch/log"
        grep -Fq "before trgm [$typo] hits {1,2,3,4} relevant 2 precision 0.500" "$scratch/log"
        grep -Fq "after trgm [$typo] hits {2,3,4} relevant 2 precision 0.667" "$scratch/log"
        grep -Fq "after english [red and $noun] query 'red' <2> '$noun' ranked {3}" "$scratch/log"
        grep -Fq "after english [the and] query  ranked {}" "$scratch/log"
        grep -Fq "query '$stem' <2> 'carg' ranked {5,8}" "$scratch/log"
        grep -Fxq "Verified $release $1 search." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'Verified'
    run depot example 0 'Verified'
    run depot alternative 0 'Verified'
    run harbour phrase 3 'Check score, language and headline for red market'
    run depot rank 3 'Expected ranked IDs'
    run harbour whole 3 'Expected fuzzy IDs'
    run depot index 3 'Missing usable GIN index for body'
    run harbour headline 3 "Check score, language and headline for market"
    run depot language 3 "Wrong before document vector"
    run depot english 3 'Check Spanish fuzzy hits'
    run depot changed 3 'Keep the source notices unchanged'
    run harbour stale 3 'Wrong after document vector'
done
