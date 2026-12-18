#!/usr/bin/env bash
# =====================================================================
#  NoSQL demo on AWS: an online shop in Amazon DynamoDB, about 20 minutes
# =====================================================================
#  Usage (Learner Lab terminal or AWS CloudShell, region us-east-1):
#    bash nosql-demo-dynamodb-aws.sh            # step-by-step demo
#    bash nosql-demo-dynamodb-aws.sh cleanup    # deletes the demo table
#
#  Needs nosql-demo-load-shop.py in the same folder (python3 + boto3,
#  both preinstalled in CloudShell).
#
#  One table, generic keys (PK, SK), one secondary index (GSI1),
#  on-demand capacity. 5,520 small items: the whole demo costs a tiny
#  fraction of a cent of the Learner Lab budget.
#
#  Plan (min):
#    1  Create the table: two keys, one index, no server   2
#    2  Load 500 customers, 20 products, 5,000 orders      3
#    3  Q1: one customer's profile (GetItem)               2
#    4  Q2: one customer's orders, Query vs Scan           4
#    5  Q3: everything SHIPPED in December (the index)     3
#    6  Q4: three kettles, four buyers (conditional write) 3
#    7  Summary and clean up                               1
#                                                         --
#                                                         18  (+2 min questions)
# =====================================================================

set -euo pipefail

export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_PAGER=""
TABLE="${TABLE:-Shop}"
HERE="$(cd "$(dirname "$0")" && pwd)"

# ---------- helpers ----------
B=$'\e[1m'; C=$'\e[36m'; Y=$'\e[33m'; G=$'\e[32m'; M=$'\e[35m'; R=$'\e[0m'

step()   { echo; echo "${B}${C}==== Step $1. $2 ====${R}"; }
say()    { echo "${Y}$*${R}"; }
cmd()    { echo "${G}\$ $1${R}"; }
pause()  { [[ -n "${NO_PAUSE:-}" ]] && return 0; echo; read -r -p "${B}[Enter] to continue...${R}" _; }

# Capacity log for the summary at the end
LOG_DESC=(); LOG_CU=()
log_cu() { LOG_DESC+=("$1"); LOG_CU+=("$2"); }

cleanup() {
  if aws dynamodb describe-table --table-name "${TABLE}" >/dev/null 2>&1; then
    aws dynamodb delete-table --table-name "${TABLE}" >/dev/null
    aws dynamodb wait table-not-exists --table-name "${TABLE}"
    say "Table ${TABLE} deleted."
  else
    say "Table ${TABLE} does not exist. Nothing to clean up."
  fi
}

if [[ "${1:-}" == "cleanup" ]]; then cleanup; exit 0; fi

if aws dynamodb describe-table --table-name "${TABLE}" >/dev/null 2>&1; then
  say "Table ${TABLE} already exists. Run: bash $(basename "$0") cleanup"
  exit 1
fi

# =====================================================================
step 1 "Create the table: two keys, one index, no server"
say "Look at what we do NOT specify: no server size, no columns."
say "Only the two key attributes (PK, SK), one secondary index, and pay-per-request billing."
cmd "aws dynamodb create-table --table-name ${TABLE} --key-schema PK(HASH) SK(RANGE) --billing-mode PAY_PER_REQUEST ..."
aws dynamodb create-table --table-name "${TABLE}" \
  --attribute-definitions AttributeName=PK,AttributeType=S AttributeName=SK,AttributeType=S \
                          AttributeName=GSI1PK,AttributeType=S AttributeName=GSI1SK,AttributeType=S \
  --key-schema AttributeName=PK,KeyType=HASH AttributeName=SK,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST \
  --global-secondary-indexes '[{"IndexName":"GSI1","KeySchema":[{"AttributeName":"GSI1PK","KeyType":"HASH"},{"AttributeName":"GSI1SK","KeyType":"RANGE"}],"Projection":{"ProjectionType":"ALL"}}]' \
  --tags Key=course,Value=sgh-cloud-computing Key=session,Value=12 \
  --query 'TableDescription.[TableName,TableStatus,BillingModeSummary.BillingMode]' --output text
printf "Waiting for the table to become ACTIVE"
aws dynamodb wait table-exists --table-name "${TABLE}"
echo " done."
say "Open the DynamoDB console in a second tab: the table is there, with no servers anywhere."
pause

# =====================================================================
step 2 "Load 500 customers, 20 products, 5,000 orders"
say "Three kinds of items in ONE table: customer profiles, orders and products."
say "Orders sit next to their customer (same PK); products have a stock counter."
cmd "TABLE=${TABLE} python3 nosql-demo-load-shop.py"
TABLE="${TABLE}" python3 "${HERE}/nosql-demo-load-shop.py"
say "Remember PROD#7: a kettle with only 3 left in stock."
say "In the console, open 'Explore items': items with different attributes live side by side (schema-on-read)."
pause

# =====================================================================
step 3 "Q1: one customer's profile (GetItem)"
say "The question contains the full key, so DynamoDB goes straight to one partition."
cmd "aws dynamodb get-item --key PK=CUST#42, SK=PROFILE --return-consumed-capacity TOTAL"
OUT=$(aws dynamodb get-item --table-name "${TABLE}" \
  --key '{"PK":{"S":"CUST#42"},"SK":{"S":"PROFILE"}}' \
  --return-consumed-capacity TOTAL \
  --query '[Item.name.S, Item.city.S, ConsumedCapacity.CapacityUnits]' --output text)
IFS=$'\t' read -r NAME CITY CU <<<"${OUT}"
echo "  name: ${NAME}   city: ${CITY}"
echo "  ${M}capacity units: ${CU}${R}"
log_cu "Q1 GetItem (1 item)" "${CU}"
say "Half a read unit: one key, one eventually consistent read."
pause

# =====================================================================
step 4 "Q2: one customer's orders, Query vs Scan"
say "Query: partition key = CUST#42 and sort key begins with ORDER#. The sort key gives date order for free."
cmd "aws dynamodb query --key-condition-expression \"PK = :c AND begins_with(SK, :o)\""
aws dynamodb query --table-name "${TABLE}" \
  --key-condition-expression "PK = :c AND begins_with(SK, :o)" \
  --expression-attribute-values '{":c":{"S":"CUST#42"},":o":{"S":"ORDER#"}}' \
  --projection-expression "SK, #s, #t" \
  --expression-attribute-names '{"#s":"status","#t":"total"}' \
  --query 'Items[].[SK.S, status.S, total.N]' --output table
read -r QCOUNT QSCANNED QCU < <(aws dynamodb query --table-name "${TABLE}" \
  --key-condition-expression "PK = :c AND begins_with(SK, :o)" \
  --expression-attribute-values '{":c":{"S":"CUST#42"},":o":{"S":"ORDER#"}}' \
  --select COUNT --return-consumed-capacity TOTAL \
  --query '[Count, ScannedCount, ConsumedCapacity.CapacityUnits]' --output text)
echo "  Query:  Count=${QCOUNT}  ScannedCount=${QSCANNED}  ${M}capacity units=${QCU}${R}"
log_cu "Q2 Query (one partition)" "${QCU}"
pause

say "Now the same question as a Scan with a filter. Predict ScannedCount before pressing Enter."
pause
cmd "aws dynamodb scan --filter-expression \"PK = :c AND begins_with(SK, :o)\""
read -r SCOUNT SSCANNED SCU < <(aws dynamodb scan --table-name "${TABLE}" \
  --filter-expression "PK = :c AND begins_with(SK, :o)" \
  --expression-attribute-values '{":c":{"S":"CUST#42"},":o":{"S":"ORDER#"}}' \
  --select COUNT --return-consumed-capacity TOTAL \
  --query '[Count, ScannedCount, ConsumedCapacity.CapacityUnits]' --output text)
echo "  Scan:   Count=${SCOUNT}  ScannedCount=${SSCANNED}  ${M}capacity units=${SCU}${R}"
log_cu "Q2 Scan + filter (whole table)" "${SCU}"
say "Same answer. The Query read one partition; the Scan read the whole table, and we paid for all of it."
say "Now imagine 500 million items instead of 5,520."
pause

# =====================================================================
step 5 "Q3: everything SHIPPED in December (the secondary index)"
say "No customer ID in this question, so it gets its own key: GSI1PK = STATUS#SHIPPED, GSI1SK = date."
cmd "aws dynamodb query --index-name GSI1 --key-condition-expression \"GSI1PK = :s AND GSI1SK BETWEEN :a AND :b\""
read -r GCOUNT GCU < <(aws dynamodb query --table-name "${TABLE}" --index-name GSI1 \
  --key-condition-expression "GSI1PK = :s AND GSI1SK BETWEEN :a AND :b" \
  --expression-attribute-values '{":s":{"S":"STATUS#SHIPPED"},":a":{"S":"2026-12-01"},":b":{"S":"2026-12-31"}}' \
  --select COUNT --return-consumed-capacity INDEXES \
  --query '[Count, ConsumedCapacity.CapacityUnits]' --output text)
echo "  Orders shipped in December: ${GCOUNT}   ${M}capacity units=${GCU}${R}"
log_cu "Q3 Query on GSI1" "${GCU}"
say "The index is a copy kept up to date by DynamoDB: every write to the table is also a write to the index."
pause

# =====================================================================
step 6 "Q4: three kettles, four buyers (conditional write)"
say "Each buyer decrements the stock, but only if stock >= 1. The check and the write are one atomic step."
cmd "aws dynamodb update-item --update-expression \"SET stock = stock - :one\" --condition-expression \"stock >= :one\""
for buyer in 1 2 3 4; do
  if LEFT=$(aws dynamodb update-item --table-name "${TABLE}" \
        --key '{"PK":{"S":"PROD#7"},"SK":{"S":"META"}}' \
        --update-expression "SET stock = stock - :one" \
        --condition-expression "stock >= :one" \
        --expression-attribute-values '{":one":{"N":"1"}}' \
        --return-values UPDATED_NEW --query 'Attributes.stock.N' --output text 2>/tmp/nosql-demo-err); then
    echo "  Buyer ${buyer}: bought a kettle. Left in stock: ${LEFT}"
  else
    echo "  Buyer ${buyer}: ${M}$(grep -o 'ConditionalCheckFailedException' /tmp/nosql-demo-err || cat /tmp/nosql-demo-err)${R}"
  fi
done
say "No lock, no transaction manager, no overselling."
say "When one condition is not enough, DynamoDB also has transactions across up to 100 items (TransactWriteItems)."
pause

# =====================================================================
step 7 "Summary and clean up"
printf "  %-34s %s\n" "Operation" "Capacity units"
for i in "${!LOG_DESC[@]}"; do printf "  %-34s %s\n" "${LOG_DESC[$i]}" "${LOG_CU[$i]}"; done
say "Four questions, four keys, zero joins. And not a single server sized, installed or patched."
echo
read -r -p "${B}Delete the table now? [y/N] ${R}" ANSWER || ANSWER="n"
if [[ "${ANSWER}" =~ ^[Yy] ]]; then cleanup; else say "Kept. Delete it later with: bash $(basename "$0") cleanup"; fi
