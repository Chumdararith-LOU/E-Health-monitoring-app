#!/usr/bin/env bash
# One entry point for everything you run by hand.
#
#   ./ehealth.sh dev     run the API and web on this PC      (start, stop, status, logs, ...)
#   ./ehealth.sh mobile  build or run the phone app          (apk dev, apk prod, run dev, ...)
#   ./ehealth.sh aws     the AWS deployment                  (not set up yet)
#
# Add "help" to any of them for its commands, e.g.  ./ehealth.sh dev help
# Details: docs/scripts.md
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
}

area=${1:-help}
[ $# -eq 0 ] || shift

case $area in
  dev) exec bash scripts/dev.sh "$@" ;;
  mobile)
    if [ $# -eq 0 ] || [ "$1" = help ]; then
      sed -n '2,10p' mobile/build.sh | sed 's/^# \{0,1\}//' | sed 's#\./build.sh#./ehealth.sh mobile#'
      exit 0
    fi
    exec bash mobile/build.sh "$@"
    ;;
  aws) exec bash scripts/aws.sh "$@" ;;
  help | -h | --help) usage ;;
  *)
    echo "Unknown area: $area" >&2
    echo >&2
    usage >&2
    exit 1
    ;;
esac
