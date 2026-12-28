#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate
xcodebuild -scheme Atoll -configuration Debug -destination 'platform=macOS' -derivedDataPath .derived build
xcodebuild -scheme AtollCLI -configuration Debug -destination 'platform=macOS' -derivedDataPath .derived build
APP=".derived/Build/Products/Debug/Atoll.app"
open "$APP"
echo "Atoll launched: $APP"
