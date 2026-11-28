#!/usr/bin/env bash
# Usage: export-screenshots.sh <xcresult> <output-dir>
# Exports test attachments and gives images readable names. Never fails the job.
RESULT="${1:-TestResults.xcresult}"
OUT="${2:-Screenshots}"

if [ ! -e "$RESULT" ]; then
  echo "export-screenshots: $RESULT not found; nothing to export."
  exit 0
fi
mkdir -p "$OUT"
if ! xcrun xcresulttool export attachments --path "$RESULT" --output-path "$OUT"; then
  echo "export-screenshots: xcresulttool export failed; continuing."
  exit 0
fi

OUT="$OUT" python3 - <<'PY' || echo "export-screenshots: rename step failed; keeping raw files."
import json, os, re, shutil

out = os.environ["OUT"]
manifest = os.path.join(out, "manifest.json")
if not os.path.exists(manifest):
    print("no manifest.json; exported files:", sorted(os.listdir(out)))
    raise SystemExit(0)

data = json.load(open(manifest, encoding="utf-8"))

def walk(node, found):
    if isinstance(node, dict):
        if "exportedFileName" in node or "suggestedHumanReadableName" in node:
            found.append(node)
        for v in node.values():
            walk(v, found)
    elif isinstance(node, list):
        for v in node:
            walk(v, found)

items = []
walk(data, items)
print("manifest attachments found:", len(items))
used = set()
copied = 0
for it in items:
    src_name = it.get("exportedFileName") or it.get("name")
    if not src_name:
        continue
    src = os.path.join(out, src_name)
    if not os.path.isfile(src):
        continue
    ext = os.path.splitext(src_name)[1] or os.path.splitext(it.get("suggestedHumanReadableName", ""))[1]
    if ext.lower() not in (".png", ".jpg", ".jpeg", ".heic"):
        continue
    human = it.get("suggestedHumanReadableName") or it.get("name") or os.path.splitext(src_name)[0]
    human = os.path.splitext(human)[0]
    # Xcode appends _<n>_<UUID> to attachment names; strip the UUID tail.
    human = re.sub(r"_\d+_[0-9A-Fa-f-]{36}$", "", human)
    safe = re.sub(r"[^A-Za-z0-9._-]+", "_", human).strip("._") or "attachment"
    name, n = safe + ext, 1
    while name.lower() in used:
        n += 1
        name = f"{safe}-{n}{ext}"
    used.add(name.lower())
    dst = os.path.join(out, name)
    shutil.copyfile(src, dst)
    if os.path.abspath(dst) != os.path.abspath(src):
        os.remove(src)  # one file per screenshot: drop the hashed raw copy
    copied += 1
print("readable copies written:", copied)
PY
exit 0
