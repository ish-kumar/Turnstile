#!/bin/zsh
# Tests, builds a universal app and zips it for a GitHub release: dist/Turnstile-<version>.zip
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
mkdir -p dist
zip="dist/Turnstile-$version.zip"
rm -f "$zip"
ditto -c -k --keepParent Turnstile.app "$zip"
shasum -a 256 "$zip"
