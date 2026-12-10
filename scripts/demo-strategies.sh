#!/usr/bin/env bash
# Record each release strategy. Requires the gateway Service to be forwarded to $GATEWAY.
set -euo pipefail
cd "$(dirname "$0")/.."
context="${KUBE_CONTEXT:-tbonk-homework}"
gateway="${GATEWAY:-http://127.0.0.1:8080}"
out="${1:-docs/evidence/hw8}"
mkdir -p "$out"
k() { kubectl --context "$context" "$@"; }

sample() {
  local name="$1" count="${2:-40}" header="${3:-}"
  python3 - "$gateway" "$count" "$header" > "$out/$name.txt" << 'PY'
import sys, urllib.request
base, count, header = sys.argv[1], int(sys.argv[2]), sys.argv[3]
headers = {}
if header:
    name, value = header.split(":", 1)
    headers[name] = value
counts = {}
for _ in range(count):
    request = urllib.request.Request(base + "/live", headers=headers)
    with urllib.request.urlopen(request, timeout=5) as response:
        body = response.read().decode()
    counts[body] = counts.get(body, 0) + 1
for body, n in sorted(counts.items()):
    print(f"{n}\t{body}")
PY
  cat "$out/$name.txt"
}

echo "=== rolling v1 -> v2 ===" | tee "$out/rolling.log"
k -n tbonk set env deployment/tbonk APP_VERSION=v2 | tee -a "$out/rolling.log"
k -n tbonk rollout status deployment/tbonk --timeout=300s | tee -a "$out/rolling.log"
k -n tbonk get pods -l app=tbonk -o wide | tee -a "$out/rolling.log"

echo "=== blue/green: v1, then v2, then rollback to v1 ===" | tee "$out/blue-green.log"
k apply -f k8s/gateway/route-v1.yaml
sleep 2
sample blue-v1 30
k apply -f k8s/gateway/route-v2.yaml
sleep 2
sample green-v2 30
k apply -f k8s/gateway/route-v1.yaml
sleep 2
sample blue-rollback 30
cat "$out"/blue-*.txt "$out"/green-*.txt | tee -a "$out/blue-green.log"

echo "=== canary 90/10 -> 50/50 -> 0/100 ===" | tee "$out/canary.log"
k apply -f k8s/gateway/route-canary-90.yaml
sleep 3
sample canary-90 150
k apply -f k8s/gateway/route-canary-50.yaml
sleep 3
sample canary-50 150
k apply -f k8s/gateway/route-canary-0.yaml
sleep 3
sample canary-0 80
cat "$out"/canary-*.txt | tee -a "$out/canary.log"

echo "=== A/B by X-Audience: beta ===" | tee "$out/ab.log"
k apply -f k8s/gateway/route-ab.yaml
sleep 2
sample ab-default 20
sample ab-beta 20 "X-Audience:beta"
cat "$out"/ab-*.txt | tee -a "$out/ab.log"

echo "=== shadow: client sees v1, v2 receives a copy ===" | tee "$out/shadow.log"
k apply -f k8s/gateway/route-shadow.yaml
sleep 3
# /live is not written to the application log, so the mirror is shown on /api/tasks.
python3 - "$gateway" > "$out/shadow-client.txt" << 'PY'
import sys, urllib.request
base = sys.argv[1]
for _ in range(8):
    with urllib.request.urlopen(base + "/api/tasks", timeout=5) as response:
        print(response.status, response.headers.get("X-App-Version"))
PY
cat "$out/shadow-client.txt"
k -n tbonk logs -l app=tbonk-v2 --since=30s --tail=40 | tee "$out/shadow-v2.log" | tail -20
echo "client responses:" | tee -a "$out/shadow.log"
cat "$out/shadow-client.txt" | tee -a "$out/shadow.log"
