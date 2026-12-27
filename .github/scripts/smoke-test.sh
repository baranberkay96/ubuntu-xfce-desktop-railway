#!/usr/bin/env bash
# Starts the image as Railway does (volume on /config, not PID 1) and checks
# the health path, the login, and a restart with the same volume.
set -euo pipefail

readonly IMAGE="${1:?usage: smoke-test.sh <image>}"
readonly NAME="desktop-smoke"
readonly URL="http://127.0.0.1:3000"
readonly READY_TIMEOUT_SECONDS=180
password="$(openssl rand -hex 16)"

cleanup() {
  local result=$?
  if (( result != 0 )); then docker logs --tail 100 "$NAME" || true; fi
  docker rm -f "$NAME" > /dev/null 2>&1 || true
  docker volume rm "$NAME" > /dev/null 2>&1 || true
  exit "$result"
}
trap cleanup EXIT

code() { curl -s -o /dev/null -m 10 -w '%{http_code}' "$@" || true; }

expect() {
  local label="$1" want="$2" got="$3"
  echo "${label}: ${got}"
  [[ "$got" == "$want" ]] || { echo "FAILED: ${label}, expected ${want}"; return 1; }
}

wait_ready() {
  local start=$SECONDS
  until [[ "$(code "$URL/healthz")" == 200 ]]; do
    (( SECONDS - start < READY_TIMEOUT_SECONDS )) || { echo "FAILED: not healthy in time"; return 1; }
    sleep 2
  done
  echo "healthy after $(( SECONDS - start )) s"
}

docker run -d --init --name "$NAME" -p 127.0.0.1:3000:3000 \
  -v "$NAME:/config" -e PASSWORD="$password" "$IMAGE" > /dev/null

wait_ready
expect "without login" 401 "$(code "$URL/")"
expect "wrong password" 401 "$(code -u ubuntu:wrong-password "$URL/")"
expect "with login" 200 "$(code -u "ubuntu:$password" "$URL/")"

docker restart -t 15 "$NAME" > /dev/null
wait_ready
expect "with login after restart" 200 "$(code -u "ubuntu:$password" "$URL/")"
