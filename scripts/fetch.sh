#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# fetch.sh — Fetch GLM Coding Plan usage data via 3 API endpoints
# Usage: fetch.sh <api_key> [start_time] [end_time]
#   start_time/end_time format: "YYYY-MM-DD HH:MM:SS"
#   Default range: last 7 days
###############################################################################

API_KEY="${1:?Usage: fetch.sh <api_key> [start_time] [end_time]}"
START_TIME="${2:-}"
END_TIME="${3:-}"

BASE="https://bigmodel.cn/api/monitor/usage"
AUTH="Authorization: Bearer ${API_KEY}"

# Default date range: last 7 days
if [ -z "$START_TIME" ]; then
    START_TIME=$(date -d '-7 days' '+%Y-%m-%d 00:00:00')
fi
if [ -z "$END_TIME" ]; then
    END_TIME=$(date '+%Y-%m-%d 23:59:59')
fi

# URL-encode spaces as +
START_ENC="${START_TIME// /+}"
END_ENC="${END_TIME// /+}"

# Temp dir for concurrent curl outputs
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT

# Fire 3 concurrent requests
curl -s --max-time 15 -H "$AUTH" \
    "${BASE}/quota/limit" \
    > "$TMPDIR/q" 2>/dev/null || true &
PID1=$!

curl -s --max-time 15 -H "$AUTH" \
    "${BASE}/model-usage?startTime=${START_ENC}&endTime=${END_ENC}" \
    > "$TMPDIR/m" 2>/dev/null || true &
PID2=$!

curl -s --max-time 15 -H "$AUTH" \
    "${BASE}/tool-usage?startTime=${START_ENC}&endTime=${END_ENC}" \
    > "$TMPDIR/t" 2>/dev/null || true &
PID3=$!

wait "$PID1" "$PID2" "$PID3" 2>/dev/null || true

# Read outputs, fallback to null
Q=$(cat "$TMPDIR/q" 2>/dev/null) || Q=""
M=$(cat "$TMPDIR/m" 2>/dev/null) || M=""
T=$(cat "$TMPDIR/t" 2>/dev/null) || T=""

[ -z "$Q" ] && Q="null"
[ -z "$M" ] && M="null"
[ -z "$T" ] && T="null"

# Merge into single JSON object
printf '{"quota":%s,"modelUsage":%s,"toolUsage":%s}\n' "$Q" "$M" "$T"
