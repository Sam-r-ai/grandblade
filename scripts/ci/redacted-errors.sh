#!/usr/bin/env bash
# Prints the useful failure lines of an xcodebuild/altool log with signing identities,
# team names and team IDs removed. Used by release.yml, whose logs are public.
# GitHub's ::add-mask:: masking still applies on top of this.
# Usage: redacted-errors.sh <logfile>
set -u
LOG="${1:-}"
if [ -z "$LOG" ] || [ ! -f "$LOG" ]; then
  echo "(no log file to summarize)"
  exit 0
fi

grep -E "error:|Error|ERROR|FAILED|failed|No profiles|No signing certificate|Provisioning profile|requires a provisioning|code signing|Code Signing|altool|UPLOAD|Validation" "$LOG" \
  | sed -E \
      -e 's/(Apple|iPhone|iOS) (Distribution|Development|Developer)(: [^"()]*)?(\([A-Z0-9]{10}\))?/\1 \2: <redacted>/g' \
      -e 's/\b[A-Z0-9]{10}\b/<id>/g' \
      -e 's/[Tt]eam "[^"]*"/team "<redacted>"/g' \
      -e "s/[Tt]eam '[^']*'/team '<redacted>'/g" \
  | awk '!seen[$0]++' \
  | tail -80
exit 0
