#!/bin/bash
# Install only the signed bundle and a link to its CLI. No skill or scan state is copied.
set -euo pipefail
cd "$(dirname "$0")"
app="$HOME/Applications/Entropy.app"
link="$HOME/.local/bin/entropy"
helper="$app/Contents/Helpers/entropy"
die() { echo "$*" >&2; exit 1; }
identity() { /usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist"; }
verify() {
  [[ ! -L "$1" && "$(identity "$1")" == com.noeltock.entropy ]] || die "Unexpected application identity"
  codesign --verify --deep --strict "$1"
  [[ "$(plutil -extract EntropyRevision raw "$1/Contents/Info.plist")" == "$(git rev-parse --short HEAD 2>/dev/null || echo local)" ]] || die 'Build revision mismatch'
  cmp Art/Entropy.icns "$1/Contents/Resources/Entropy.icns"
  cmp ../../skills/entropy/scripts/entropy.sh "$1/Contents/Resources/scripts/entropy.sh"
  cmp ../../skills/entropy/references/culprits.tsv "$1/Contents/Resources/references/culprits.tsv"
}
case "${1:-}" in
  install)
    verify dist/Entropy.app
    if [[ -e "$link" || -L "$link" ]]; then
      [[ -L "$link" && "$(readlink "$link")" == "$helper" ]] || die 'Unrelated entropy command already exists'
    fi
    if [[ -e "$app" || -L "$app" ]]; then
      [[ ! -L "$app" && "$(identity "$app")" == com.noeltock.entropy ]] || die 'Unrelated app at destination'
      if pgrep -f "^$app/Contents/MacOS/Entropy( |$)" >/dev/null; then die 'Quit Entropy before updating'; fi
    fi
    mkdir -p "$HOME/Applications" "$HOME/.local/bin"
    stage=$(mktemp -d "$HOME/Applications/.entropy-install.XXXXXXXX")
    ditto --noextattr --noqtn dist/Entropy.app "$stage/Entropy.app"
    verify "$stage/Entropy.app"
    if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
    if ! mv "$stage/Entropy.app" "$app"; then
      if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$app"; fi
      die 'Failed to install application'
    fi
    if [[ ! -L "$link" ]]; then ln -s "$helper" "$link"; fi
    if [[ -e "$stage/previous.app" ]]; then /usr/bin/trash "$stage/previous.app"; fi
    /usr/bin/trash "$stage"
    ;;
  check) ;;
  *) die 'Expected install or check' ;;
esac
verify "$app"
[[ -L "$link" && "$(readlink "$link")" == "$helper" ]] || die 'CLI link mismatch'
"$link" --help >/dev/null
echo "Verified Entropy $(plutil -extract EntropyRevision raw "$app/Contents/Info.plist"), icon, scanner, signature and CLI"
