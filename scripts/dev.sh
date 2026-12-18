#!/usr/bin/env bash
# Run the API and the web portal on this PC.   ./ehealth.sh dev <command>
#
#   start            start the API and web in the background
#   stop             stop them
#   restart          stop, then start
#   status           what is running, and the URLs (including the one for a phone)
#   logs [api|web]   follow the output; verification and reset codes show up in the API log
#   reset [-y]       delete the local database and fill it with demo data again
#   admin <email> "<name>"   create an admin account (asks for the password)
#   phone [args]     build and run the phone app against this PC (adds -d <device> etc.)
#   check            the checks to run before you push
#   help             this list
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
STATE="$ROOT/.dev" # pid files and logs, git-ignored
mkdir -p "$STATE"

if [ -t 1 ]; then
  green=$'\033[32m'; red=$'\033[31m'; dim=$'\033[2m'; reset=$'\033[0m'
else
  green=''; red=''; dim=''; reset=''
fi
say() { echo "==> $*"; }
die() { echo "${red}$*${reset}" >&2; exit 1; }

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' | sed 's#\./ehealth.sh dev#./ehealth.sh dev#'; }

# ---- helpers ----

api_port() {
  local port=''
  [ ! -f api/.env ] || port=$(sed -n 's/^PORT=\([0-9]*\).*/\1/p' api/.env | head -1)
  echo "${port:-3000}"
}
WEB_PORT=5173

lan_ip() {
  if command -v ip >/dev/null; then
    ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p'
  elif command -v ipconfig >/dev/null; then
    ipconfig getifaddr en0 2>/dev/null || true # macOS
  fi
}

pid_of() { cat "$STATE/$1.pid" 2>/dev/null || true; }
is_running() { local pid; pid=$(pid_of "$1"); [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; }
port_busy() { ss -ltn "sport = :$1" 2>/dev/null | grep -q LISTEN; }

# Start "$2..." as its own process group, so stopping it stops the whole tree.
launch() {
  local name=$1; shift
  setsid bash -c 'echo $$ > "$1"; shift; exec "$@"' _ "$STATE/$name.pid" "$@" \
    >"$STATE/$name.log" 2>&1 < /dev/null &
  # wait for the pid file, it is written a moment later
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$STATE/$name.pid" ] && break; sleep 0.1; done
}

halt() {
  local name=$1 pid
  pid=$(pid_of "$name")
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -TERM -- "-$pid" 2>/dev/null || true
    for _ in $(seq 1 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
    kill -KILL -- "-$pid" 2>/dev/null || true
  fi
  rm -f "$STATE/$name.pid"
}

# ---- commands ----

ensure_ready() {
  command -v pnpm >/dev/null || die "pnpm is not installed (corepack enable)"
  if [ ! -d node_modules ]; then say "installing packages (first run)"; pnpm install; fi
  if [ ! -f api/.env ]; then say "creating api/.env from api/.env.example"; cp api/.env.example api/.env; fi
}

cmd_start() {
  ensure_ready
  local port; port=$(api_port)
  if is_running api && is_running web; then say "already running. ./ehealth.sh dev status"; return 0; fi
  for name in api:$port web:$WEB_PORT; do
    if ! is_running "${name%%:*}" && port_busy "${name##*:}"; then
      die "port ${name##*:} is already used by something else (${name%%:*}). Stop it, or change PORT in api/.env."
    fi
  done

  # first run: build the demo database
  if [ ! -e api/data ] && ! grep -q '^DATABASE_URL=' api/.env; then
    say "no local database yet, creating one with demo data"
    pnpm --filter @ehealth/api db:reset
  fi

  is_running api || { say "starting the API"; launch api pnpm --filter @ehealth/api dev; }
  is_running web || { say "starting the web portal"; launch web pnpm --filter @ehealth/web dev; }

  say "waiting for the API"
  for _ in $(seq 1 60); do
    if curl -fs "http://localhost:$port/api/v1/health" >/dev/null 2>&1; then
      echo "${green}ready${reset}"
      cmd_status
      return 0
    fi
    is_running api || break
    sleep 1
  done
  tail -n 15 "$STATE/api.log" >&2 || true
  die "the API did not start. Full log: ./ehealth.sh dev logs api"
}

cmd_stop() {
  local was=0
  for name in web api; do
    if is_running "$name"; then say "stopping $name"; was=1; fi
    halt "$name"
  done
  [ "$was" = 1 ] || say "nothing was running"
}

cmd_status() {
  local port ip health
  port=$(api_port); ip=$(lan_ip)
  health=${red}down${reset}
  curl -fs "http://localhost:$port/api/v1/health" >/dev/null 2>&1 && health=${green}ok${reset}
  for name in api web; do
    if is_running "$name"; then
      printf '%-4s %srunning%s (pid %s)\n' "$name" "$green" "$reset" "$(pid_of "$name")"
    else
      printf '%-4s %sstopped%s\n' "$name" "$red" "$reset"
    fi
  done
  echo
  echo "API      http://localhost:$port/api/v1/health   $health"
  echo "Web      http://localhost:$WEB_PORT"
  [ -z "$ip" ] || echo "Phone    http://$ip:$port/api/v1   ${dim}(same Wi-Fi; ./ehealth.sh dev phone)${reset}"
  echo "Logs     ./ehealth.sh dev logs"
}

cmd_logs() {
  case ${1:-all} in
    api) tail -n 50 -F "$STATE/api.log" ;;
    web) tail -n 50 -F "$STATE/web.log" ;;
    all) touch "$STATE/api.log" "$STATE/web.log"; tail -n 20 -F "$STATE/api.log" "$STATE/web.log" ;;
    *) die "logs [api|web]" ;;
  esac
}

# The embedded database allows one program at a time, so the API has to be off for these.
with_api_stopped() {
  local was=0
  if is_running api; then was=1; say "stopping the API for a moment"; halt api; fi
  "$@"
  if [ "$was" = 1 ]; then cmd_start; fi
}

cmd_reset() {
  local yes=0
  [ "${1:-}" = "-y" ] && yes=1
  ensure_ready
  grep -q '^DATABASE_URL=' api/.env && die "api/.env points at a real database (DATABASE_URL). Not touching it."
  if [ "$yes" = 0 ]; then
    read -r -p "Delete the local database and re-seed demo data? [y/N] " answer
    [[ $answer =~ ^[Yy]$ ]] || { say "cancelled"; return 0; }
  fi
  with_api_stopped pnpm --filter @ehealth/api db:reset
}

cmd_admin() {
  [ $# -ge 2 ] || die 'usage: ./ehealth.sh dev admin <email> "<name>"'
  ensure_ready
  with_api_stopped pnpm --filter @ehealth/api admin:create "$@"
}

cmd_phone() {
  is_running api || say "the API is not running. Start it first: ./ehealth.sh dev start"
  exec bash mobile/build.sh run dev "$@"
}

cmd_check() {
  ensure_ready
  say "contract, types, tests"
  pnpm api:lint && pnpm typecheck && pnpm test
  if command -v flutter >/dev/null; then
    say "mobile"
    (cd mobile && flutter analyze && flutter test)
  else
    echo "${dim}flutter is not on your PATH, skipping the mobile checks${reset}"
  fi
}

cmd=${1:-help}
[ $# -eq 0 ] || shift
case $cmd in
  start) cmd_start ;;
  stop) cmd_stop ;;
  restart) cmd_stop; cmd_start ;;
  status) cmd_status ;;
  logs) cmd_logs "$@" ;;
  reset) cmd_reset "$@" ;;
  admin) cmd_admin "$@" ;;
  phone) cmd_phone "$@" ;;
  check) cmd_check ;;
  help | -h | --help) usage ;;
  *) echo "Unknown command: $cmd" >&2; echo >&2; usage >&2; exit 1 ;;
esac
