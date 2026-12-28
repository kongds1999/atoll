#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate
elif [[ ! -d Atoll.xcodeproj ]]; then
  echo "找不到 xcodegen，也没有现成的 Atoll.xcodeproj。" >&2
  echo "安装：brew install xcodegen" >&2
  exit 1
else
  echo "未安装 xcodegen，改用仓库里的 Atoll.xcodeproj。"
fi

xcodebuild -scheme Atoll -configuration Debug -destination 'platform=macOS' -derivedDataPath .derived build
xcodebuild -scheme AtollCLI -configuration Debug -destination 'platform=macOS' -derivedDataPath .derived build
APP=".derived/Build/Products/Debug/Atoll.app"
open "$APP"
echo "Atoll launched: $APP"
