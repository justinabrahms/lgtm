#!/usr/bin/env bash
# Explore the *shape* of telemetry currently in the LGTM stack.
# Shows, for each signal: what's being collected and which dimensions you can
# slice by. Terminal-native — no Grafana needed. Safe to run repeatedly.
#
# Usage: ./lgtm-explore.sh [filter]
#   filter: substring to match metric/service names (default: claude)
set -uo pipefail

FILTER="${1:-claude}"
PROM="http://localhost:9090"
LOKI="http://localhost:3101"
TEMPO="http://localhost:3299"

bold() { printf "\033[1m%s\033[0m\n" "$*"; }
rule() { printf '%s\n' "────────────────────────────────────────────────────────"; }

# ───────────────────────────── METRICS (Prometheus) ─────────────────────────
bold "📊 METRICS  (Prometheus @ $PROM)"
rule
NAMES=$(curl -s "$PROM/api/v1/label/__name__/values" \
  | python3 -c "import sys,json;print('\n'.join(sorted(n for n in json.load(sys.stdin)['data'] if '$FILTER' in n)))" 2>/dev/null)

if [ -z "$NAMES" ]; then
  echo "  (no metrics matching '$FILTER' yet — start a fresh 'claude' session and wait ~15s)"
else
  while IFS= read -r m; do
    [ -z "$m" ] && continue
    # help text + current total + which labels (dimensions) exist.
    # Everything goes via env vars — heredoc scripts can't also read piped stdin.
    METRIC="$m" \
    SERIES="$(curl -s "$PROM/api/v1/series?match[]=$m")" \
    HELP="$(curl -s "$PROM/api/v1/metadata?metric=$m")" \
    VAL="$(curl -s "$PROM/api/v1/query?query=$m")" \
    python3 <<'PY'
import json, os
metric = os.environ["METRIC"]
try:    series = json.loads(os.environ["SERIES"]).get("data", [])
except Exception: series = []
try:    help_ = json.loads(os.environ["HELP"])["data"][metric][0]["help"]
except Exception: help_ = ""
try:
    res = json.loads(os.environ["VAL"])["data"]["result"]
    total = sum(float(r["value"][1]) for r in res)
    total = f"{total:,.4f}".rstrip("0").rstrip(".")
except Exception:
    total = "?"
# collect label keys (excluding boilerplate) and up to 4 sample values each
skip = {"__name__", "job", "instance", "service_instance_id", "service_name",
        "telemetry_sdk_language", "telemetry_sdk_name", "telemetry_sdk_version",
        "host_arch", "os_type", "os_description", "host_name"}
dims = {}
for s in series:
    for k, v in s.items():
        if k in skip: continue
        dims.setdefault(k, set()).add(v)
print(f"  \033[1m{metric}\033[0m   total={total}   ({len(series)} series)")
if help_: print(f"      {help_}")
if dims:
    print(f"      slice by:")
    for k in sorted(dims):
        vals = sorted(dims[k])
        shown = ", ".join(vals[:4]) + (f"  …(+{len(vals)-4})" if len(vals) > 4 else "")
        print(f"        · {k} = {shown}")
print()
PY
  done <<< "$NAMES"
fi

# ───────────────────────────── LOGS / EVENTS (Loki) ─────────────────────────
bold "📝 LOGS & EVENTS  (Loki @ $LOKI)"
rule
echo "  event types seen (last 1h, by event_name) + how many of each:"
END=$(date +%s)000000000; START=$(( $(date +%s) - 3600 ))000000000
RESP="$(curl -s -G "$LOKI/loki/api/v1/query_range" \
  --data-urlencode 'query={service_name="claude-code"}' \
  --data-urlencode "start=$START" --data-urlencode "end=$END" \
  --data-urlencode 'limit=5000' 2>/dev/null)"
LOKI_RESP="$RESP" python3 <<'PY'
import json, os, collections
try: data = json.loads(os.environ["LOKI_RESP"])["data"]["result"]
except Exception: data = []
events = collections.Counter()
dims = collections.defaultdict(set)   # attribute label -> sample values
boring = {"service_name","service_version","scope_name","scope_version","host_arch",
          "os_type","os_version","observed_timestamp","event_timestamp","detected_level",
          "user_id","user_account_id","user_account_uuid","user_email","organization_id",
          "session_id","prompt_id","event_sequence"}
for stream in data:
    lbls = stream.get("stream", {})
    n = len(stream.get("values", []))
    events[lbls.get("event_name","?")] += n
    for k, v in lbls.items():
        if k not in boring and k != "event_name":
            dims[k].add(v)
if not events:
    print("    (no claude-code events in the last hour — new sessions emit more)")
else:
    for name, n in events.most_common(20):
        print(f"    {n:>5}×  {name}")
    print("\n  attributes you can filter/group logs by:")
    for k in sorted(dims):
        vals = sorted(str(x) for x in dims[k])
        shown = ", ".join(vals[:5]) + (f"  …(+{len(vals)-5})" if len(vals) > 5 else "")
        print(f"    · {k} = {shown}")
PY

# ───────────────────────────── TRACES (Tempo) ───────────────────────────────
echo
bold "🔗 TRACES  (Tempo @ $TEMPO)"
rule
echo "  services: $(curl -s "$TEMPO/api/search/tag/service.name/values" | python3 -c "import sys,json;print(', '.join(json.load(sys.stdin).get('tagValues',[])) or '<none>')" 2>/dev/null)"
echo "  span names seen:"
curl -s "$TEMPO/api/search/tag/name/values" | python3 -c "
import sys,json
vals=json.load(sys.stdin).get('tagValues',[])
[print('    ·',v) for v in sorted(vals)] if vals else print('    <none yet>')" 2>/dev/null
echo
echo "  recent traces (root span — how one prompt fans out):"
curl -s "$TEMPO/api/search?limit=8" | python3 -c "
import sys,json
d=json.load(sys.stdin).get('traces',[])
for t in d:
    ms=int(t.get('durationMs',0))
    print(f\"    {t.get('rootServiceName','?'):<14} {t.get('rootTraceName','?'):<28} {ms:>6}ms\")
if not d: print('    <none indexed yet>')" 2>/dev/null

echo
rule
bold "Next: open Grafana → http://localhost:3000 → Explore, pick a datasource, and"
echo "paste any name above. e.g. Prometheus: sum by (model)(claude_code_token_usage_tokens_total)"
