#!/usr/bin/env bash
# =====================================================================
#  Data warehouse / data lake demo on AWS: Amazon Athena + S3, about 20 minutes
#  (AWS Academy Learner Lab does not offer Amazon Redshift)
# =====================================================================
#  Usage (Learner Lab terminal or AWS CloudShell, region us-east-1):
#    bash dwh-demo-athena-aws.sh prepare    # before class: copies the data into your S3
#    bash dwh-demo-athena-aws.sh            # step-by-step demo
#    bash dwh-demo-athena-aws.sh cleanup    # deletes the demo's tables, database and bucket
#
#  Data: NOAA GHCN-Daily (a public dataset in S3, us-east-1): one year of
#  weather readings from stations around the world, about 1 GB of CSV.
#  Athena costs 5 USD per TB scanned (10 MB minimum per query).
#  The whole demo costs a fraction of a cent of the Learner Lab budget.
#
#  Plan (min):
#    0  Setup: bucket and data                          1
#    1  The data lake: a plain CSV file in S3           2
#    2  A table without loading any data                2
#    3  First query on CSV                              2
#    4  With CSV, fewer columns don't help              2
#    5  Converting to Parquet with partitions           3
#    6  The same query on Parquet                       2
#    7  Partitions: a good WHERE skips whole folders    2
#    8  Fun fact: the hottest days in Poland            1
#    9  A safety switch: scan limit per query           2
#   10  Summary: how much we read                       1
#                                                      --
#                                                      20
# =====================================================================

set -euo pipefail

export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
YEAR="${YEAR:-2024}"
DB="sgh_dwh"
SRC="s3://noaa-ghcn-pds/csv/by_year/${YEAR}.csv"
PRICE_PER_TB=5            # USD per TB scanned (Athena price)
WG="primary"
WG_LIMIT="sgh-demo-limit"

ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
BUCKET="sgh-dwh-${ACCOUNT}-${AWS_DEFAULT_REGION}"
RESULTS="s3://${BUCKET}/athena-results/"

# ---------- helpers ----------
B=$'\e[1m'; C=$'\e[36m'; Y=$'\e[33m'; G=$'\e[32m'; M=$'\e[35m'; R=$'\e[0m'

step()   { echo; echo "${B}${C}==== Step $1. $2 ====${R}"; }
say()    { echo "${Y}$*${R}"; }
sql()    { echo "${G}$1${R}"; }
pause()  { echo; read -r -p "${B}[Enter] to continue...${R}" _; }
table()  { if command -v column >/dev/null; then column -t -s $'\t'; else cat; fi; }

human() { awk -v b="$1" 'BEGIN{split("B KB MB GB TB",u); i=1; while (b>=1024 && i<5){b/=1024; i++}; printf "%.1f %s", b, u[i]}'; }
cost()  { awk -v b="$1" -v c="${PRICE_PER_TB}" 'BEGIN{ if (b < 10485760) b = 10485760; printf "%.5f", b/1e12*c}'; }

# Query log for the summary at the end
LOG_DESC=(); LOG_BYTES=(); LOG_MS=()

# Runs a query in Athena and waits for the result.
#   athena "SQL" "description for the log" [show_result: yes|no] [workgroup]
# Sets: QID, SCANNED (bytes), TIME_MS. Returns 1 if the query did not succeed.
athena() {
  local q="$1" desc="${2:-}" show="${3:-yes}" wg="${4:-${WG}}" state reason
  QID=$(aws athena start-query-execution --work-group "${wg}" \
          --query-string "${q}" \
          --result-configuration "OutputLocation=${RESULTS}" \
          --query QueryExecutionId --output text)
  while :; do
    state=$(aws athena get-query-execution --query-execution-id "${QID}" \
              --query 'QueryExecution.Status.State' --output text)
    case "${state}" in
      SUCCEEDED|FAILED|CANCELLED) break ;;
      *) printf "."; sleep 1 ;;
    esac
  done
  echo
  read -r SCANNED TIME_MS < <(aws athena get-query-execution --query-execution-id "${QID}" \
      --query 'QueryExecution.Statistics.[DataScannedInBytes, EngineExecutionTimeInMillis]' --output text)
  SCANNED=${SCANNED//None/0}; TIME_MS=${TIME_MS//None/0}
  if [[ "${state}" != "SUCCEEDED" ]]; then
    reason=$(aws athena get-query-execution --query-execution-id "${QID}" \
               --query 'QueryExecution.Status.StateChangeReason' --output text)
    echo "  ${M}${state}: ${reason}${R}"
    return 1
  fi
  if [[ "${show}" == "yes" ]]; then
    aws athena get-query-results --query-execution-id "${QID}" --max-items 15 \
      --query 'ResultSet.Rows[*].Data[*].VarCharValue' --output text | grep -v '^None$' | table
  fi
  printf "  ${B}Scanned:${R} %s   ${B}engine time:${R} %s ms   ${B}cost:${R} ~\$%s\n" \
    "$(human "${SCANNED}")" "${TIME_MS}" "$(cost "${SCANNED}")"
  if [[ -n "${desc}" ]]; then LOG_DESC+=("${desc}"); LOG_BYTES+=("${SCANNED}"); LOG_MS+=("${TIME_MS}"); fi
}

copy_data() {
  aws s3 mb "s3://${BUCKET}" >/dev/null 2>&1 || true
  if aws s3 ls "s3://${BUCKET}/ghcn/csv/${YEAR}.csv" >/dev/null 2>&1; then
    say "The data is already in s3://${BUCKET}/ghcn/csv/."
    return
  fi
  if ! aws s3 ls "${SRC}" --no-sign-request >/dev/null 2>&1; then
    echo "${M}Could not find ${SRC}. NOAA changes its folder layout; check:${R}"
    echo "  aws s3 ls s3://noaa-ghcn-pds/ --no-sign-request"
    echo "then rerun with the corrected path (the SRC variable in this script) or another year: YEAR=2023 bash $0 prepare"
    exit 1
  fi
  say "Copying ${SRC} to s3://${BUCKET}/ghcn/csv/ (a server-side S3 copy, usually under a minute)..."
  aws s3 cp "${SRC}" "s3://${BUCKET}/ghcn/csv/${YEAR}.csv" --only-show-errors
  say "Done."
}

# ---------- special modes ----------
case "${1:-}" in
  prepare)
    copy_data
    exit 0 ;;
  cleanup)
    athena "DROP TABLE IF EXISTS ${DB}.ghcn_parquet" "" no || true
    athena "DROP TABLE IF EXISTS ${DB}.ghcn_csv" "" no || true
    athena "DROP DATABASE IF EXISTS ${DB}" "" no || true
    aws athena delete-work-group --work-group "${WG_LIMIT}" --recursive-delete-option >/dev/null 2>&1 || true
    aws s3 rb "s3://${BUCKET}" --force >/dev/null && echo "Deleted bucket ${BUCKET}."
    exit 0 ;;
esac

clear || true
echo "${B}A data lake on AWS: Amazon Athena + S3${R}"
echo "Account: ${ACCOUNT}   region: ${AWS_DEFAULT_REGION}   data year: ${YEAR}"
pause

# ---------- 0 ----------
step 0 "Setup: bucket and data"
say "Our Learner Lab doesn't include Amazon Redshift. But AWS has a second way to run SQL on big data:"
say "Amazon Athena. No cluster and no loading: it reads files straight from S3."
say "We pay for the bytes it scans, ${PRICE_PER_TB} USD per terabyte, just like BigQuery on-demand."
copy_data
pause

# ---------- 1 ----------
step 1 "The data lake: a plain CSV file in S3"
aws s3 ls "s3://${BUCKET}/ghcn/csv/" --human-readable --summarize
echo
say "The first lines of the file:"
aws s3 cp "s3://${BUCKET}/ghcn/csv/${YEAR}.csv" - 2>/dev/null | head -5 || true
FIRST=$(aws s3 cp "s3://${BUCKET}/ghcn/csv/${YEAR}.csv" - 2>/dev/null | head -1 || true)
if [[ "${FIRST}" == ID,* || "${FIRST}" == id,* ]]; then HEADER=1; else HEADER=0; fi
echo
say "Station, date, measurement type (TMAX = maximum temperature, PRCP = precipitation...), value."
say "Temperatures are in tenths of a degree. Right now this is our whole 'lake': one file."
pause

# ---------- 2 ----------
step 2 "A table without loading any data"
athena "CREATE DATABASE IF NOT EXISTS ${DB}" "" no
SQL_2="CREATE EXTERNAL TABLE IF NOT EXISTS ${DB}.ghcn_csv (
  station_id STRING, obs_date STRING, element STRING, data_value INT,
  m_flag STRING, q_flag STRING, s_flag STRING, obs_time STRING)
ROW FORMAT DELIMITED FIELDS TERMINATED BY ','
LOCATION 's3://${BUCKET}/ghcn/csv/'
TBLPROPERTIES ('skip.header.line.count' = '${HEADER}')"
sql "${SQL_2}"
athena "${SQL_2}" "" no
say "Nothing was copied or loaded. The table is only a description of the file in the AWS Glue catalog."
say "That's the difference between a warehouse and a data lake: here the files come first, the schema is added later."
pause

# ---------- 3 ----------
step 3 "First query on CSV"
SQL_3="SELECT COUNT(*) AS readings,
       ROUND(AVG(data_value) / 10.0, 1) AS avg_tmax_c
FROM ${DB}.ghcn_csv
WHERE element = 'TMAX' AND station_id LIKE 'PL%'"
sql "${SQL_3}"
say "The average daily maximum temperature in Poland in ${YEAR}:"
athena "${SQL_3}" "CSV: average TMAX in Poland"
say "Athena read the whole file, although it only needed two columns and one measurement type."
pause

# ---------- 4 ----------
step 4 "With CSV, fewer columns don't help"
SQL_4="SELECT COUNT(*) AS readings FROM ${DB}.ghcn_csv WHERE station_id LIKE 'PL%'"
sql "${SQL_4}"
say "Now we use only one column. Will we read less?"
pause
athena "${SQL_4}" "CSV: one column"
say "The same amount. CSV is a row format: to find one column, you have to read whole lines."
say "In BigQuery, fewer columns meant less data. Not here, because the file isn't columnar. Let's fix that."
pause

# ---------- 5 ----------
step 5 "Converting to Parquet with partitions"
say "With one query (CTAS) we write the same data as Parquet, a columnar and compressed format,"
say "partitioned by measurement type. We keep the five most important types."
athena "DROP TABLE IF EXISTS ${DB}.ghcn_parquet" "" no
aws s3 rm "s3://${BUCKET}/ghcn/parquet/" --recursive --only-show-errors || true
SQL_5="CREATE TABLE ${DB}.ghcn_parquet
WITH (format = 'PARQUET', write_compression = 'SNAPPY',
      external_location = 's3://${BUCKET}/ghcn/parquet/',
      partitioned_by = ARRAY['element'])
AS SELECT station_id, obs_date, data_value, q_flag, element
FROM ${DB}.ghcn_csv
WHERE element IN ('TMAX', 'TMIN', 'PRCP', 'SNOW', 'SNWD')"
sql "${SQL_5}"
athena "${SQL_5}" "CTAS: CSV -> Parquet" no
echo
say "This is what it looks like in S3: a partition is just a folder."
aws s3 ls "s3://${BUCKET}/ghcn/parquet/"
aws s3 ls "s3://${BUCKET}/ghcn/parquet/" --recursive --human-readable --summarize | tail -2
pause

# ---------- 6 ----------
step 6 "The same query on Parquet"
SQL_6="SELECT COUNT(*) AS readings,
       ROUND(AVG(data_value) / 10.0, 1) AS avg_tmax_c
FROM ${DB}.ghcn_parquet
WHERE element = 'TMAX' AND station_id LIKE 'PL%'"
sql "${SQL_6}"
athena "${SQL_6}" "Parquet: average TMAX in Poland"
say "The same result from a fraction of the data. Two tricks are at work:"
say "  - Parquet is columnar, so we only read station_id and data_value,"
say "  - the filter element = 'TMAX' opens only the element=TMAX folder and skips the rest."
pause

# ---------- 7 ----------
step 7 "Partitions: a good WHERE skips whole folders"
SQL_7A="SELECT MAX(data_value) / 10.0 AS max_c FROM ${DB}.ghcn_parquet
WHERE station_id LIKE 'PL%' AND data_value > 300"
SQL_7B="SELECT MAX(data_value) / 10.0 AS max_c FROM ${DB}.ghcn_parquet
WHERE station_id LIKE 'PL%' AND data_value > 300 AND element = 'TMAX'"
sql "1: ${SQL_7A//$'\n'/ }"
sql "2: ${SQL_7B//$'\n'/ }"
say "Question for the room: which one reads less, and why?"
pause
athena "${SQL_7A}" "Parquet: no partition filter"
athena "${SQL_7B}" "Parquet: with partition filter"
say "The second one opened only one folder out of five. The first had to look into all of them."
say "(The first also gives a different answer: without the filter it mixes temperatures with precipitation."
say " A good WHERE is about correctness too.)"
pause

# ---------- 8 ----------
step 8 "Fun fact: the hottest days in Poland"
SQL_8="SELECT obs_date AS day, MAX(data_value) / 10.0 AS tmax_c, COUNT(*) AS stations
FROM ${DB}.ghcn_parquet
WHERE element = 'TMAX' AND station_id LIKE 'PL%'
GROUP BY obs_date
ORDER BY tmax_c DESC
LIMIT 5"
say "Who remembers the hottest days of ${YEAR}? Make a guess before I show the answer."
pause
athena "${SQL_8}" "Parquet: hottest days"
pause

# ---------- 9 ----------
step 9 "A safety switch: scan limit per query"
say "In Athena you can create a workgroup with a limit on how much data one query may scan."
say "We set the minimum, 10 MB, and run the query from step 3 on the CSV file."
if aws athena create-work-group --name "${WG_LIMIT}" \
     --configuration "ResultConfiguration={OutputLocation=${RESULTS}},EnforceWorkGroupConfiguration=true,BytesScannedCutoffPerQuery=10485760" \
     >/dev/null 2>&1 || aws athena get-work-group --work-group "${WG_LIMIT}" >/dev/null 2>&1; then
  athena "${SQL_3}" "" yes "${WG_LIMIT}" || true
  say "Athena stopped the query once it hit the limit. This is how companies protect the budget from mistakes."
else
  say "${M}Learner Lab did not allow creating a workgroup. Show this step on a slide instead.${R}"
fi
pause

# ---------- 10 ----------
step 10 "Summary: how much we read"
{
  printf "Query\tScanned\tTime [ms]\tCost [USD]\n"
  for i in "${!LOG_DESC[@]}"; do
    printf "%s\t%s\t%s\t%s\n" "${LOG_DESC[$i]}" "$(human "${LOG_BYTES[$i]}")" "${LOG_MS[$i]}" "$(cost "${LOG_BYTES[$i]}")"
  done
} | table
echo
say "What we saw:"
say "  1. A data lake: files in S3 and SQL with no servers and no loading."
say "  2. Format matters: CSV is read in full, Parquet only the columns you need."
say "  3. Partitions: a filter on the partition column skips whole folders."
say "  4. We pay for bytes, so 'read less' means exactly 'pay less'."
echo
echo "${B}Read less, pay less.${R}"
echo
say "After class: bash dwh-demo-athena-aws.sh cleanup"
