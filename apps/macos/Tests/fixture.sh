#!/bin/bash
# Only test binaries compiled with ENTROPY_FIXTURE use this home.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
base=$(mktemp -d "$PWD/build/cache-test.XXXXXXXX")
export ENTROPY_FIXTURE_HOME="$base/home"
export ENTROPY_HOME="$base/home" ENTROPY_STATE_DIR="$base/home/.local/state/entropy"
export ENTROPY_TMP_ROOT="$base/tmp" ENTROPY_REPOS_DIR="$base/repos" ENTROPY_USER_TMP="$base/tmp"
export ENTROPY_MIN_MB=0 ENTROPY_NO_HISTORY="" ENTROPY_MIN_PROC_AGE=0
export ENTROPY_CULPRITS="$base/paths.tsv"
mkdir -p "$base/home/Library/Caches/pip" "$base/home/backups" "$base/repos" "$base/tmp" "$base/bin"
printf 'disposable cached wheel\n' > "$base/home/Library/Caches/pip/example"
printf 'keep this\n' > "$base/home/backups/sentinel"
awk -F'\t' '$1=="path" && ($2=="pip" || $2=="backups")' ../../skills/entropy/references/culprits.tsv > "$base/paths.tsv"
for name in launchctl docker pgrep; do ln -s /usr/bin/false "$base/bin/$name"; done
printf '#!/bin/bash\necho "101 1 00:09 100 0.0 fixture"\n' > "$base/bin/ps"
printf '#!/bin/bash\nprintf "p101\\ncfixture\\nn/fixture\\n"\n' > "$base/bin/lsof"
chmod +x "$base/bin/ps" "$base/bin/lsof"
sleep 1
PATH="$base/bin:/usr/bin:/bin:/usr/sbin:/sbin" bash ../../skills/entropy/scripts/entropy.sh --held > "$base/report"
cli="$PWD/dist/Fixture/Helpers/entropy"
case "${1:-}" in
  test) exec "$PWD/dist/Fixture/Helpers/Check" ;;
  smoke) exec python3 Tests/cli.py "$cli" ;;
  move) ;;
  *) echo 'Expected test, smoke or move' >&2; exit 2 ;;
esac
"$cli" status > "$base/status.json"
run=$(/usr/bin/plutil -extract run raw "$base/status.json")
ref=$(/usr/bin/plutil -extract recommendations.0.id raw "$base/status.json")
"$cli" check --run "$run" "$ref" > "$base/check.json"
if "$cli" clean --run "$run" "$ref" --yes > "$base/reject.json"; then exit 1; fi
if "$cli" clean --run 1 "$ref" > "$base/stale.json"; then exit 1; fi
if "$cli" clean --run "$run" E9999 > "$base/unknown.json"; then exit 1; fi
"$PWD/dist/Fixture/Helpers/TestCleanup"
"$cli" receipts > "$base/receipts.json"
test "$(/usr/bin/plutil -extract receipts.0.state raw "$base/receipts.json")" = trashed
test -f "$base/home/backups/sentinel"
echo "PASS fixture scanner, agent check and persisted receipt"
