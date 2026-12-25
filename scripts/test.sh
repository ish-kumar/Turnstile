#!/bin/zsh
# Runs the tests. With only the Command Line Tools, swift test needs pointing at their Testing.framework.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(xcode-select -p)" != *CommandLineTools* ]]; then exec swift test; fi
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
swift test --build-system native -Xswiftc -F$F -Xlinker -F$F -Xlinker -rpath -Xlinker $F
