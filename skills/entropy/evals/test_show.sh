#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export ENTROPY_STATE_DIR="$(mktemp -d)"
trap '/usr/bin/trash "$ENTROPY_STATE_DIR"' EXIT
mkdir "$ENTROPY_STATE_DIR/runs"
echo '{"host":"fixture","ts":123,"items":[{"id":"E2","key":"path:pip","target":"/example cache"}],"held":[{"id":"E4"}]}' > "$ENTROPY_STATE_DIR/runs/123.json"
show() { bash scripts/entropy.sh --show "$@"; }
show 123 E2 | grep -q 'target: /example cache'
show 123 E2 --json | /usr/bin/perl -MJSON::PP -ne 'exit !(decode_json($_)->{row}{key} eq "path:pip")'
for id in E4 E1 - 'E2;x'; do if show 123 "$id" 2>/dev/null; then exit 1; fi; done
if show ../123 E2; then exit 1; fi
if show 124 E2 2>/dev/null; then exit 1; fi
echo "PASS saved scan lookup"
