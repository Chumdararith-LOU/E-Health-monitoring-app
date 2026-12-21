#!/usr/bin/env bash
# Build or run the mobile app against the dev (your PC) or prod (hosted) API.
#
#   ./build.sh apk dev      debug APK that talks to this PC over the LAN
#   ./build.sh apk prod     release APK that talks to the hosted API
#   ./build.sh aab prod     release app bundle (for the Play Store)
#   ./build.sh run dev      run on the phone (picks it for you; -d <id> to choose)
#   ./build.sh connect <ip:port>   connect a phone over Wi-Fi (remembered for next time)
#
# Settings come from build.env (copy build.env.example). Environment variables win.
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

[ $# -ge 2 ] || usage
if [ "$1" = connect ]; then
  # wireless debugging: pair once with `adb pair`, then this saves the address for later
  mkdir -p ../.dev
  adb connect "$2" && echo "$2" > ../.dev/phone
  exit 0
fi
action=$1
target=$2
shift 2 # anything left goes to flutter, e.g. -d <device id>

# read build.env without overriding what is already set in the shell
if [ -f build.env ]; then
  while IFS='=' read -r key value || [ -n "$key" ]; do
    [[ $key =~ ^[A-Z_]+$ ]] || continue
    value=${value%$'\r'}
    [ -n "${!key:-}" ] || export "$key=$value"
  done < build.env
fi

lan_ip() {
  local ip=''
  if command -v ip >/dev/null; then
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
  elif command -v ipconfig >/dev/null; then
    ip=$(ipconfig getifaddr en0 2>/dev/null || true) # macOS
  fi
  echo "$ip"
}

case $target in
  dev)
    mode=--debug
    if [ -z "${DEV_API_URL:-}" ]; then
      ip=$(lan_ip)
      [ -n "$ip" ] || { echo "Could not find this PC's IP. Set DEV_API_URL in build.env." >&2; exit 1; }
      DEV_API_URL="http://$ip:${API_PORT:-3000}/api/v1"
    fi
    api_url=$DEV_API_URL
    ;;
  prod)
    mode=--release
    api_url=${PROD_API_URL:-https://ehealth.kongvong.com/api/v1}
    [[ $api_url == https://* ]] || { echo "PROD_API_URL must start with https:// (got $api_url)" >&2; exit 1; }
    ;;
  *) usage ;;
esac

command -v flutter >/dev/null || { echo "flutter is not on your PATH" >&2; exit 1; }

defines=("--dart-define=API_BASE_URL=$api_url")
[ -z "${SHARE_BASE_URL:-}" ] || defines+=("--dart-define=SHARE_BASE_URL=$SHARE_BASE_URL")

echo "==> $action ($target) using $api_url"
flutter pub get

case $action in
  apk) flutter build apk "$mode" "${defines[@]}" "$@" ;;
  aab) flutter build appbundle "$mode" "${defines[@]}" "$@" ;;
  run)
    # no -d given: use the one Android phone that is connected
    if ! [[ " $* " == *" -d "* || " $* " == *" --device-id"* ]]; then
      phones() { flutter devices 2>/dev/null | awk -F'•' '/android/ { gsub(/^ +| +$/, "", $2); print $2 }'; }
      found=$(phones)
      if [ -z "$found" ] && [ -f ../.dev/phone ]; then
        echo "==> no phone found, reconnecting to $(cat ../.dev/phone)"
        adb connect "$(cat ../.dev/phone)" >/dev/null 2>&1 || true
        found=$(phones)
      fi
      count=$(printf '%s\n' "$found" | grep -c . || true)
      if [ "$count" -eq 1 ]; then
        set -- -d "$found" "$@"
      elif [ "$count" -gt 1 ]; then
        echo "More than one phone: pick one with -d. Found:" >&2; printf '  %s\n' $found >&2; exit 1
      else
        echo "No phone found. Plug it in, or connect over Wi-Fi: ./ehealth.sh mobile connect <ip:port>" >&2; exit 1
      fi
    fi
    flutter run "$mode" "${defines[@]}" "$@" ;;
  *) usage ;;
esac
