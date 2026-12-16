#!/usr/bin/env bash
# Build or run the mobile app against the dev (your PC) or prod (hosted) API.
#
#   ./build.sh apk dev      debug APK that talks to this PC over the LAN
#   ./build.sh apk prod     release APK that talks to the hosted API
#   ./build.sh aab prod     release app bundle (for the Play Store)
#   ./build.sh run dev      run on the connected phone or emulator
#
# Settings come from build.env (copy build.env.example). Environment variables win.
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

[ $# -ge 2 ] || usage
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
  run) flutter run "$mode" "${defines[@]}" "$@" ;;
  *) usage ;;
esac
