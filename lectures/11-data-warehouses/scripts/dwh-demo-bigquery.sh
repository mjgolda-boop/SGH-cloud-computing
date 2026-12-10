#!/usr/bin/env bash
# =====================================================================
#  Data warehouse demo in BigQuery (Cloud Shell), about 20 minutes
# =====================================================================
#  Usage:
#    gcloud config set project YOUR_PROJECT
#    bash dwh-demo-bigquery.sh              # step-by-step demo
#    bash dwh-demo-bigquery.sh cleanup      # deletes the dataset the demo created
#
#  Works in the free BigQuery sandbox (no credit card).
#  The script waits for Enter after each step, so you set the pace.
#
#  Plan (min):
#    0  Setup                                          1
#    1  A ready-made warehouse: tables and fact schema 2
#    2  Previewing data for free                       1
#    3  You pay for the columns you read (+ Wikipedia) 3
#    4  A business question                            2
#    5  What happened inside: the query plan           2
#    6  Free the second time: the results cache        1
#    7  Building our own warehouse: fact + dimension   3
#    8  Same result, different read: partitions       3
#    9  A safety switch: maximum bytes billed          1
#   10  What we actually read + summary                1
#                                                     --
#                                                     20
# =====================================================================

set -euo pipefail

DATASET="${DATASET:-warehouse_demo}"
PUB="bigquery-public-data.thelook_ecommerce"
WIKI="bigquery-public-data.wikipedia.pageviews_2024"
PRICE_PER_TIB=6.25        # on-demand, USD per TiB (US list price, December 2026)
LOC="US"

PROJECT="$(gcloud config get-value project 2>/dev/null || true)"
if [[ -z "${PROJECT}" || "${PROJECT}" == "(unset)" ]]; then
  echo "No project set. Run: gcloud config set project YOUR_PROJECT"
  exit 1
fi
command -v jq >/dev/null || { echo "jq not found (Cloud Shell should have it)."; exit 1; }

# ---------- helpers ----------
B=$'\e[1m'; C=$'\e[36m'; Y=$'\e[33m'; G=$'\e[32m'; M=$'\e[35m'; R=$'\e[0m'

step()     { echo; echo "${B}${C}==== Step $1. $2 ====${R}"; }
say()      { echo "${Y}$*${R}"; }
sql()      { echo "${G}$1${R}"; }
pause()    { echo; read -r -p "${B}[Enter] to continue...${R}" _; }

human() { awk -v b="$1" 'BEGIN{split("B KB MB GB TB",u); i=1; while (b>=1024 && i<5){b/=1024; i++}; printf "%.1f %s", b, u[i]}'; }
cost()  { awk -v b="$1" -v c="${PRICE_PER_TIB}" 'BEGIN{printf "%.4f", b/1099511627776*c}'; }

# Dry run: how much data a query would read. Runs nothing and costs nothing.
# Returns a byte count, or "REJECTED: <reason>".
estimate() {
  local out
  if out="$(bq --location="${LOC}" query --use_legacy_sql=false --dry_run "$1" 2>&1)"; then
    { grep -oE '[0-9]+ bytes' <<<"${out}" | grep -oE '[0-9]+' | head -1; } || echo 0
  else
    echo "REJECTED: $({ grep -oE 'Cannot query[^.]*|Query exceeded[^.]*|Error[^.]*' <<<"${out}" | head -1; } || echo "${out}" | tail -1)"
  fi
}
report() {
  if [[ "$2" == REJECTED* ]]; then
    printf "  %-42s %s\n" "$1" "${M}$2${R}"
  else
    printf "  %-42s %12s   ~ \$%s\n" "$1" "$(human "$2")" "$(cost "$2")"
  fi
}

# Runs a query under our own job ID, so we can look at its statistics afterwards.
LAST_JOB=""
run() {   # $1 = SQL, $2 = optional extra bq flags (e.g. --nouse_cache)
  LAST_JOB="sgh_demo_$(date +%s%N)"
  bq --location="${LOC}" query --job_id="${LAST_JOB}" --use_legacy_sql=false \
     --format=pretty --max_rows=15 ${2:-} "$1"
}
job_stats() {
  bq --location="${LOC}" show --format=json -j "$1"
}

# ---------- cleanup ----------
if [[ "${1:-}" == "cleanup" ]]; then
  bq rm -r -f -d "${PROJECT}:${DATASET}" && echo "Deleted dataset ${DATASET}."
  exit 0
fi

clear || true
echo "${B}Data warehousing in BigQuery: demo${R}"
echo "Project: ${PROJECT}"
pause

# ---------- 0 ----------
step 0 "Setup" 1
say "Creating dataset '${DATASET}' in the US location. The public data we use also lives in the US,"
say "and BigQuery doesn't combine data from different regions in one query."
bq --location="${LOC}" mk --dataset --description "SGH data warehouse demo" "${PROJECT}:${DATASET}" >/dev/null 2>&1 \
  && say "Created dataset ${DATASET}." || say "Dataset ${DATASET} already exists, using it."
say "Notice: we didn't create a single server. In BigQuery there is no cluster to order."
pause

# ---------- 1 ----------
step 1 "A ready-made warehouse: the star schema" 2
say "A fictional online clothing shop, published by Google as a public dataset."
bq ls --format=pretty "${PUB/./:}"
echo
say "order_items is the FACT table: one row = one item sold. Its columns:"
bq show --format=json "${PUB/./:}.order_items" \
  | jq -r '.schema.fields[] | "  \(.name)\t\(.type)"' | column -t
say "The rest are DIMENSIONS: products (what), users (to whom), distribution_centers (from where)."
say "Facts in the middle, dimensions around them: a star schema."
pause

# ---------- 2 ----------
step 2 "Previewing data for free" 1
say "bq head reads a few rows without running a query. It costs nothing."
bq head -n 5 "${PUB/./:}.order_items"
say "In the console, the Preview tab does the same. Don't write SELECT * just to look at data."
pause

# ---------- 3 ----------
step 3 "You pay for the columns you read" 3
SQL_A="SELECT * FROM \`${PUB}.order_items\` LIMIT 10"
SQL_B="SELECT status, sale_price FROM \`${PUB}.order_items\`"
SQL_C="SELECT status, COUNT(*) AS items FROM \`${PUB}.order_items\` GROUP BY status"
sql "A: ${SQL_A}"
sql "B: ${SQL_B}"
sql "C: ${SQL_C}"
say "Asking BigQuery how much data each query would read (dry run, free):"
report "A: all columns + LIMIT 10" "$(estimate "${SQL_A}")"
report "B: two columns" "$(estimate "${SQL_B}")"
report "C: one column" "$(estimate "${SQL_C}")"
say "LIMIT limits the result, not the reading. Fewer columns = less data: that's columnar storage."
pause
say "That table is small. Let's look at a big one: a whole year of Wikipedia page views, 2024."
SQL_W1="SELECT title, SUM(views) AS views FROM \`${WIKI}\` WHERE wiki = 'en' GROUP BY title ORDER BY views DESC LIMIT 10"
SQL_W2="SELECT title, SUM(views) AS views FROM \`${WIKI}\` WHERE DATE(datehour) = '2024-11-30' AND wiki = 'en' GROUP BY title ORDER BY views DESC LIMIT 10"
sql "no date filter:   ... WHERE wiki = 'en'"
sql "with date filter: ... WHERE DATE(datehour) = '2024-11-30' AND wiki = 'en'"
report "Whole year" "$(estimate "${SQL_W1}")"
report "One day (one partition)" "$(estimate "${SQL_W2}")"
say "If the first query is REJECTED, the table owner switched on a mandatory partition filter:"
say "a safety switch against reading the whole year. We'll come back to this in step 8."
pause

# ---------- 4 ----------
step 4 "A business question: revenue by category" 2
SQL_4="SELECT p.category, ROUND(SUM(oi.sale_price)) AS revenue
FROM \`${PUB}.order_items\` AS oi
JOIN \`${PUB}.products\` AS p ON oi.product_id = p.id
WHERE oi.status = 'Complete'
GROUP BY p.category ORDER BY revenue DESC LIMIT 10"
sql "${SQL_4}"
report "Estimate" "$(estimate "${SQL_4}")"
pause
run "${SQL_4}" --nouse_cache   # no cache, so step 5 gets a full query plan
JOB_4="${LAST_JOB}"
pause

# ---------- 5 ----------
step 5 "What happened inside: the query plan" 2
say "BigQuery splits every query into stages and runs them on many machines at once."
job_stats "${JOB_4}" | jq -r '
  .statistics.query.queryPlan[]
  | "  \(.name)\trows in: \(.recordsRead)\trows out: \(.recordsWritten)\tslot ms: \(.slotMs // "?")"' | column -t -s $'\t'
echo
job_stats "${JOB_4}" | jq -r '
  .statistics as $s
  | "  Elapsed time:          \((($s.endTime|tonumber) - ($s.startTime|tonumber))) ms",
    "  Total slot time:       \($s.query.totalSlotMs // "?") ms",
    "  Bytes billed:          \($s.query.totalBytesBilled)"'
say "Total slot time (the CPU time of all machines added up) is usually bigger than the elapsed time."
say "That gap is parallelism: many machines worked on one query at the same time."
pause

# ---------- 6 ----------
step 6 "Free the second time: the results cache" 1
say "Running exactly the same query again."
run "${SQL_4}" >/dev/null
job_stats "${LAST_JOB}" | jq -r '
  "  Served from cache:  \(.statistics.query.cacheHit)",
  "  Bytes billed:       \(.statistics.query.totalBytesBilled)"'
say "The data hasn't changed, so BigQuery returned the stored result: 0 bytes, 0 dollars."
pause

# ---------- 7 ----------
step 7 "Building our own warehouse: fact + dimension" 3
say "We copy the facts into our dataset and PARTITION them by year,"
say "and CLUSTER (sort) them by status and product."
say "Partitions on a number (the year), not a date: in the sandbox, daily partitions older than 60 days are deleted."
SQL_7A="CREATE OR REPLACE TABLE \`${PROJECT}.${DATASET}.fact_sales\`
PARTITION BY RANGE_BUCKET(sale_year, GENERATE_ARRAY(2019, 2031, 1))
CLUSTER BY status, product_id
AS SELECT order_id, user_id, product_id, status, sale_price, created_at,
          EXTRACT(YEAR FROM created_at) AS sale_year
FROM \`${PUB}.order_items\`"
sql "${SQL_7A}"
bq --location="${LOC}" query --use_legacy_sql=false "${SQL_7A}" >/dev/null && say "Done: ${DATASET}.fact_sales"
SQL_7B="CREATE OR REPLACE TABLE \`${PROJECT}.${DATASET}.dim_product\` AS
SELECT id AS product_id, name, brand, category, department, retail_price
FROM \`${PUB}.products\`"
sql "${SQL_7B}"
bq --location="${LOC}" query --use_legacy_sql=false "${SQL_7B}" >/dev/null && say "Done: ${DATASET}.dim_product"
pause
say "This is what the fact table looks like inside: one partition per year."
bq --location="${LOC}" query --use_legacy_sql=false --format=pretty "
SELECT partition_id AS sale_year, total_rows AS row_count,
       ROUND(total_logical_bytes / POW(1024, 2), 2) AS mb
FROM \`${PROJECT}.${DATASET}.INFORMATION_SCHEMA.PARTITIONS\`
WHERE table_name = 'fact_sales'
ORDER BY partition_id"
say "A partition is a physically separate piece of the table. A query can skip it without opening it."
pause

# ---------- 8 ----------
step 8 "Same result, different read: partitions" 3
YEAR=$(bq --location="${LOC}" query --use_legacy_sql=false --format=csv \
  "SELECT MAX(sale_year) - 1 FROM \`${PROJECT}.${DATASET}.fact_sales\`" | tail -1)
say "We take the last full year in the data: ${YEAR}."
SQL_NO="SELECT p.category, ROUND(SUM(f.sale_price)) AS revenue
FROM \`${PROJECT}.${DATASET}.fact_sales\` AS f
JOIN \`${PROJECT}.${DATASET}.dim_product\` AS p USING (product_id)
WHERE EXTRACT(YEAR FROM f.created_at) = ${YEAR} AND f.status = 'Complete'
GROUP BY p.category ORDER BY revenue DESC LIMIT 10"
SQL_YES="SELECT p.category, ROUND(SUM(f.sale_price)) AS revenue
FROM \`${PROJECT}.${DATASET}.fact_sales\` AS f
JOIN \`${PROJECT}.${DATASET}.dim_product\` AS p USING (product_id)
WHERE f.sale_year = ${YEAR} AND f.status = 'Complete'
GROUP BY p.category ORDER BY revenue DESC LIMIT 10"
sql "Two queries that differ in a single WHERE line:"
sql "  1: WHERE EXTRACT(YEAR FROM f.created_at) = ${YEAR}"
sql "  2: WHERE f.sale_year = ${YEAR}"
say "Question for the room: which one reads less, and why?"
pause
report "1: filter on the date (reads every year)" "$(estimate "${SQL_NO}")"
report "2: filter on the partition column" "$(estimate "${SQL_YES}")"
say "Same year, same result. Only the filter on the partition column lets BigQuery skip the other years."
pause
run "${SQL_YES}"
pause

# ---------- 9 ----------
step 9 "A safety switch: maximum bytes billed" 1
SQL_9="SELECT * FROM \`${PUB}.order_items\`"
EST=$(estimate "${SQL_9}")
[[ "${EST}" =~ ^[0-9]+$ ]] || EST=20971520
LIMIT=$(( EST / 2 ))
say "SELECT * on order_items would read $(human "${EST}"). Setting a limit of $(human "${LIMIT}") and running it:"
sql "bq query --maximum_bytes_billed=${LIMIT} '${SQL_9}'"
if out=$(bq --location="${LOC}" query --use_legacy_sql=false --maximum_bytes_billed="${LIMIT}" \
          --format=none "${SQL_9}" 2>&1); then
  say "The query went through (unexpectedly). BigQuery's response:"; echo "${out}"
else
  echo "  ${M}$({ grep -oE 'Query exceeded[^.]*\.?' <<<"${out}" | head -1; } || echo "${out}" | tail -1)${R}"
  say "Stopped before it cost anything. You can set the same limit for a whole project."
fi
pause

# ---------- 10 ----------
step 10 "What we actually read + summary" 1
bq --location="${LOC}" query --use_legacy_sql=false --format=pretty --max_rows=15 "
SELECT FORMAT_TIMESTAMP('%H:%M:%S', creation_time) AS run_time,
       IFNULL(statement_type, '') AS stmt_type,
       cache_hit,
       ROUND(total_bytes_billed / POW(1024, 2), 1) AS mb_billed,
       SUBSTR(REGEXP_REPLACE(query, r'\s+', ' '), 1, 55) AS query_text
FROM \`region-us\`.INFORMATION_SCHEMA.JOBS_BY_USER
WHERE creation_time > TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 HOUR)
  AND job_type = 'QUERY' AND state = 'DONE'
ORDER BY creation_time DESC
LIMIT 15"
echo
say "What we saw:"
say "  1. Columnar storage: you pay for the columns you read, not for LIMIT."
say "  2. Partitions: a good WHERE lets BigQuery skip whole pieces of a table."
say "  3. Many machines at once, and we didn't manage a single server."
say "  4. The cache and the bytes limit protect the budget."
echo
echo "${B}Read less, pay less.${R}"
echo
say "Dataset '${DATASET}' is still there. Delete it with: bash dwh-demo-bigquery.sh cleanup"
