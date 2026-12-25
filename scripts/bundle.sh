#!/bin/zsh
# Builds and signs Turnstile.app in the project root. UNIVERSAL=1 builds for Apple silicon and Intel.
#
# macOS ties the Accessibility permission to the signature. Ad-hoc signing ("-") changes with every build, so the
# permission is lost each time. A "Turnstile Dev" code-signing certificate in your keychain is used when there is
# one (see CONTRIBUTING.md), or set SIGN_ID to another identity.
set -euo pipefail
cd "$(dirname "$0")/.."

# With only the Command Line Tools, the default build system fails ("Unknown error parsing property list").
BUILD=(-c release)
[[ "$(xcode-select -p)" == *CommandLineTools* ]] && BUILD+=(--build-system native)

APP=Turnstile.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [[ -n "${UNIVERSAL:-}" ]]; then
  bins=()
  for arch in arm64 x86_64; do
    args=("${BUILD[@]}" --triple "$arch-apple-macosx15.0" --scratch-path ".build/$arch")
    swift build "${args[@]}"
    bins+=("$(swift build "${args[@]}" --show-bin-path)/Turnstile")
  done
  lipo -create "${bins[@]}" -output "$APP/Contents/MacOS/Turnstile"
else
  swift build "${BUILD[@]}"
  cp "$(swift build "${BUILD[@]}" --show-bin-path)/Turnstile" "$APP/Contents/MacOS/"
fi
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

if [[ -z "${SIGN_ID:-}" ]]; then
  SIGN_ID="-"
  if security find-identity -p codesigning | grep '"Turnstile Dev"' >/dev/null; then SIGN_ID="Turnstile Dev"; fi
fi
codesign --force --sign "$SIGN_ID" --identifier dev.turnstile.app "$APP"
if [[ "$SIGN_ID" == "-" ]]; then
  echo "note: ad-hoc signed. macOS will ask for Accessibility again after every rebuild (see CONTRIBUTING.md)."
fi
echo "built $APP"
