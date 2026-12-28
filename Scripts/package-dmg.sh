#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Atoll/Info.plist)"
DERIVED=".derived-release"
DIST="dist"
STAGE="$DIST/dmg-stage"
APP_SRC="$DERIVED/Build/Products/Release/Atoll.app"
CLI_SRC="$DERIVED/Build/Products/Release/atoll"
DMG="$DIST/Atoll-${VERSION}.dmg"
VOL="Atoll"

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate
fi

xcodebuild -scheme Atoll -configuration Release -destination 'platform=macOS' -derivedDataPath "$DERIVED" build
xcodebuild -scheme AtollCLI -configuration Release -destination 'platform=macOS' -derivedDataPath "$DERIVED" build

rm -rf "$STAGE"
mkdir -p "$STAGE" "$DIST"
ditto "$APP_SRC" "$STAGE/Atoll.app"
cp "$CLI_SRC" "$STAGE/atoll"
chmod +x "$STAGE/atoll"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/安装说明.txt" <<'EOF'
把 Atoll.app 拖到 Applications。

这是本机开发签名的安装包，第一次打开如果被系统拦住：
1. 在访达里右键 Atoll，选“打开”
2. 或到 系统设置 → 隐私与安全性，选择仍要打开

命令行工具 atoll 可复制到 /usr/local/bin。
应用打开后，本地接口在 http://127.0.0.1:47821
EOF

rm -f "$DMG"
hdiutil create \
  -volname "$VOL" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG"

echo "DMG ready: $DMG"
ls -lh "$DMG"
