#!/usr/bin/env bash
# Check that the Pages site of a SPROuT Day repository serves this run's build.
#
# Used by pages.yml after each deployment. Reads from the environment:
#   PAGE_URL  the site address from actions/deploy-pages
#   LATEST    the release marked "Latest", which current/ must serve
#   MARKER    this run's marker (<run id>-<attempt>); assemble_pages.sh
#             wrote deploy/<MARKER>.txt with the latest tag into the site
#
# The marker file has a new address in every run, so an older deployment
# cannot answer for it; every request also asks caches not to answer and
# carries a query string of its own. Exits non-zero when the site is stale.

set -euo pipefail

base="${PAGE_URL%/}"
attempts=12
interval=10

fetch() {
  # Prints the body on HTTP 200 and nothing otherwise; never aborts.
  local body status
  body="$(curl -s --max-time 20 -H 'Cache-Control: no-cache' \
    -w '\n%{http_code}' "$1?v=${MARKER}-$(date +%s%N)" || true)"
  status="${body##*$'\n'}"
  if [ "$status" = "200" ]; then
    printf '%s' "${body%$'\n'*}"
  fi
}

for attempt in $(seq 1 "$attempts"); do
  served="$(fetch "${base}/deploy/${MARKER}.txt")"
  if [ "$served" = "$LATEST" ]; then
    echo "This run's site is live (attempt ${attempt}): marker names ${LATEST}"
    break
  fi
  echo "Attempt ${attempt}: marker not served yet"
  if [ "$attempt" -eq "$attempts" ]; then
    echo "ERROR: deploy/${MARKER}.txt was not served; the site is stale" >&2
    exit 1
  fi
  sleep "$interval"
done

for attempt in $(seq 1 "$attempts"); do
  current="$(fetch "${base}/current/release.txt")"
  if [ "$current" = "$LATEST" ]; then
    echo "current/ serves ${LATEST}"
    break
  fi
  echo "Attempt ${attempt}: current/ serves '${current}', expected ${LATEST}"
  if [ "$attempt" -eq "$attempts" ]; then
    echo "ERROR: current/ does not serve ${LATEST}" >&2
    exit 1
  fi
  sleep "$interval"
done

for path in "" current/ releases/; do
  status="$(curl -s --max-time 20 -o /dev/null -w '%{http_code}' "${base}/${path}" || true)"
  echo "${base}/${path}: HTTP ${status}"
  if [ "$status" != "200" ]; then
    exit 1
  fi
done
