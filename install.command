#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/Cronos.app"
dest="$HOME/Applications/Cronos.app"
if [[ "${1:-}" == "--test-install" ]]; then
  dest="$(mktemp -d)/Cronos.app"
  echo "$dest"
elif [[ -e "$dest" || -e /Applications/Cronos.app ]]; then
  echo "Cronos already exists. Quit Cronos and review the upgrade instructions in README.md."
  exit 1
fi
codesign --verify --strict -R='anchor apple generic and identifier "io.github.cronosapp.desktop" and certificate leaf[subject.OU] = "387JPYGC5W"' "$app"
spctl --assess --type execute "$app"
mkdir -p "$(dirname "$dest")"
ditto "$app" "$dest"
codesign --verify --deep --strict "$dest"
if [[ "$#" == 0 ]]; then
  "$dest/Contents/MacOS/cronos-cli" setup
  open "$dest"
fi
