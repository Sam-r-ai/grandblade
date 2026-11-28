#!/usr/bin/env bash
# Prints the UDID of an iPhone simulator on the newest installed iOS runtime.
# Diagnostics go to stderr so callers can capture stdout directly.
set -euo pipefail

JSON="$(xcrun simctl list devices available --json)"
RUNTIMES="$(xcrun simctl list runtimes available --json)"

UDID="$(JSON="$JSON" python3 - <<'PY'
import json, os, re, sys

data = json.loads(os.environ["JSON"])["devices"]

def ver(key):
    m = re.search(r"iOS-(\d+(?:-\d+)*)$", key)
    return tuple(int(x) for x in m.group(1).split("-")) if m else None

runtimes = [(ver(k), k) for k in data if ver(k) is not None and any(
    d.get("isAvailable", True) and "iPhone" in d["name"] for d in data[k])]
if not runtimes:
    sys.exit(0)
runtimes.sort()
key = runtimes[-1][1]
devs = [d for d in data[key] if d.get("isAvailable", True) and "iPhone" in d["name"]]
print("runtime: " + key, file=sys.stderr)
for pref in ("iPhone 17", "iPhone 16", "iPhone 17 Pro", "iPhone 16 Pro"):
    for d in devs:
        if d["name"] == pref:
            print("device: " + d["name"], file=sys.stderr)
            print(d["udid"])
            sys.exit(0)
print("device: " + devs[0]["name"], file=sys.stderr)
print(devs[0]["udid"])
PY
)"

if [ -n "$UDID" ]; then
  echo "$UDID"
  exit 0
fi

echo "No available iPhone simulator; creating one." >&2
RT="$(RUNTIMES="$RUNTIMES" python3 - <<'PY'
import json, os, re
rts = [r for r in json.loads(os.environ["RUNTIMES"])["runtimes"]
       if r.get("isAvailable", True) and r.get("platform", "iOS") == "iOS"
       and r["identifier"].split(".")[-1].startswith("iOS-")]
def ver(r):
    m = re.search(r"iOS-(\d+(?:-\d+)*)$", r["identifier"])
    return tuple(int(x) for x in m.group(1).split("-"))
rts.sort(key=ver)
print(rts[-1]["identifier"] if rts else "")
PY
)"
if [ -z "$RT" ]; then
  echo "No iOS runtime installed." >&2
  exit 1
fi
DT="$(xcrun simctl list devicetypes --json | python3 -c '
import json, sys
t = [d for d in json.load(sys.stdin)["devicetypes"] if "iPhone" in d["name"]]
pref = [d for d in t if d["name"] in ("iPhone 17", "iPhone 16")]
print((pref or t)[-1]["identifier"] if t else "")
')"
if [ -z "$DT" ]; then
  echo "No iPhone device type available." >&2
  exit 1
fi
xcrun simctl create "CI iPhone" "$DT" "$RT"
