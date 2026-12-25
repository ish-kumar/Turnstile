#!/bin/zsh
# Tests, builds a universal app and makes the disk image for a GitHub release: dist/Turnstile-<version>.dmg
# Always release with the same certificate, or everyone who updates has to grant Accessibility again.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/test.sh
UNIVERSAL=1 ./scripts/bundle.sh
if codesign -dv Turnstile.app 2>&1 | grep 'Signature=adhoc' >/dev/null; then
  echo "error: ad-hoc signed; releases need a stable certificate (see CONTRIBUTING.md)" >&2
  exit 1
fi
codesign --verify --strict Turnstile.app

version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
dmg="dist/Turnstile-$version.dmg"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto Turnstile.app "$stage/Turnstile.app"
ln -s /Applications "$stage/Applications"
cp "docs/Read me first.txt" "$stage/"
mkdir -p dist
hdiutil create -quiet -ov -volname "Turnstile $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg"
shasum -a 256 "$dmg"
