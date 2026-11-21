#!/usr/bin/env bash
# Smoke test: start ww-edge with a stub upstream on spare ports, under its own project and network, and check
# every hostname reaches the right app. Leaves nothing running. Usage: test/smoke.sh
set -euo pipefail
cd "$(dirname "$0")/.."
export HTTP_PORT=18080 HTTPS_PORT=18443 EDGE_NETWORK=ww-edge-test
dc() { docker compose -p ww-edge-test -f compose.yaml -f test/compose.test.yaml "$@"; }
trap 'dc down -v >/dev/null 2>&1' EXIT

dc up -d --quiet-pull
out=$(dc exec -T caddy caddy validate --config /etc/caddy/Caddyfile 2>&1) || { echo "$out"; echo "FAIL Caddyfile does not validate"; exit 1; }

check() { # host expected
  local got=""
  for _ in $(seq 1 20); do
    got=$(curl -sk --resolve "$1:$HTTPS_PORT:127.0.0.1" "https://$1:$HTTPS_PORT/" || true)
    [ "$got" = "$2" ] && break
    sleep 0.5
  done
  if [ "$got" = "$2" ]; then echo "ok   $1 -> $2"; else echo "FAIL $1: expected '$2', got '$got'"; fail=1; fi
}
fail=0
check camporeeconductor.com "v1 landing"
check composer.camporeeconductor.com "v1 composer"
check collator.camporeeconductor.com "v1 collator"
check demo.camporeeconductor.com "v2 demo hub"
check collator-demo.camporeeconductor.com "v2 collator"
check composer-demo.camporeeconductor.com "v2 composer"
check v2.camporeeconductor.com "v2 composer"
check elephantexchange.app "elephant exchange"
code=$(curl -sk -o /dev/null -w '%{http_code} %{redirect_url}' --resolve "www.elephantexchange.app:$HTTPS_PORT:127.0.0.1" "https://www.elephantexchange.app:$HTTPS_PORT/x?y=1" || true)
if [ "$code" = "301 https://elephantexchange.app/x?y=1" ]; then echo "ok   www.elephantexchange.app redirects"; else echo "FAIL www.elephantexchange.app: got '$code'"; fail=1; fi
# An unknown hostname must not reach any app.
code=$(curl -sk -o /dev/null -w '%{http_code}' --resolve "nope.example.com:$HTTPS_PORT:127.0.0.1" "https://nope.example.com:$HTTPS_PORT/" || true)
if [ "$code" = "200" ]; then echo "FAIL unknown host answered 200"; fail=1; else echo "ok   unknown host refused ($code)"; fi

# Elephant Exchange down (its container unreachable): the back-soon page for pages, a JSON 503 for the app's calls.
dc stop stub >/dev/null 2>&1
got=$(curl -sk -w ' %{http_code}' --resolve "elephantexchange.app:$HTTPS_PORT:127.0.0.1" "https://elephantexchange.app:$HTTPS_PORT/games/abc" || true)
case "$got" in *"Back in a minute"*" 503") echo "ok   elephantexchange.app down -> back-soon page (503)";; *) echo "FAIL elephantexchange.app down: got '${got: -80}'"; fail=1;; esac
got=$(curl -sk -w ' %{http_code} %{content_type}' --resolve "elephantexchange.app:$HTTPS_PORT:127.0.0.1" "https://elephantexchange.app:$HTTPS_PORT/api/health" || true)
case "$got" in *'"error"'*" 503 application/json"*) echo "ok   elephantexchange.app/api down -> JSON 503";; *) echo "FAIL elephantexchange.app/api down: got '$got'"; fail=1;; esac
exit $fail
