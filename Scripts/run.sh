#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate
fi
xcodebuild -scheme Atoll -configuration Debug -destination 'platform=macOS' -derivedDataPath .derived build
xcodebuild -scheme AtollCLI -configuration Debug -destination 'platform=macOS' -derivedDataPath .derived build
APP=".derived/Build/Products/Debug/Atoll.app"
open "$APP"
echo "Atoll launched: $APP"
