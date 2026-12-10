#!/bin/bash
# Bygger PolySeek.app med motoren slskd indbygget.
#   ./build.sh                   → seneste slskd
#   SLSKD_VERSION=0.24.5 ./build.sh   → en bestemt version
# Resultat: dist/PolySeek.app (Intel + Apple Silicon)
set -euo pipefail
cd "$(dirname "$0")"

DIST=dist; rm -rf "$DIST"; mkdir -p "$DIST"
CACHE=.slskd-cache; mkdir -p "$CACHE"
SLSKD_VERSION="${SLSKD_VERSION:-latest}"

# ---------- 1. Hent slskd til begge processorer ----------
if [ "$SLSKD_VERSION" = "latest" ]; then
  API="https://api.github.com/repos/slskd/slskd/releases/latest"
else
  API="https://api.github.com/repos/slskd/slskd/releases/tags/$SLSKD_VERSION"
fi
echo "▶︎ Finder slskd ($SLSKD_VERSION) …"
if [ -n "${GITHUB_TOKEN:-}" ]; then
  curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" "$API" -o "$CACHE/release.json"
else
  curl -fsSL "$API" -o "$CACHE/release.json"
fi
TAG=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["tag_name"])' "$CACHE/release.json")
echo "  version $TAG"

for ARCH in arm64 x64; do
  DEST="$CACHE/$TAG/slskd-$ARCH"
  if [ ! -x "$DEST/slskd" ]; then
    URL=$(python3 - "$CACHE/release.json" "$ARCH" <<'PY'
import json, sys
rel = json.load(open(sys.argv[1])); arch = sys.argv[2]
for a in rel["assets"]:
    n = a["name"].lower()
    if n.endswith(".zip") and f"osx-{arch}" in n:
        print(a["browser_download_url"]); break
PY
)
    if [ -z "$URL" ]; then echo "✗ Fandt ingen macOS-$ARCH-udgave af slskd $TAG"; exit 1; fi
    echo "  henter $(basename "$URL")"
    rm -rf "$DEST"; mkdir -p "$DEST"
    curl -fsSL "$URL" -o "$CACHE/slskd-$ARCH.zip"
    unzip -q "$CACHE/slskd-$ARCH.zip" -d "$DEST"
    chmod +x "$DEST/slskd"
  fi
done

# ---------- 2. Byg PolySeek ----------
echo "▶︎ Bygger PolySeek …"
if swift build -c release --product PolySeek --arch arm64 --arch x86_64 2>/dev/null; then
  BIN=$(swift build -c release --product PolySeek --arch arm64 --arch x86_64 --show-bin-path)/PolySeek
else
  echo "  (universal-build kræver fuld Xcode – bygger til denne Mac i stedet)"
  swift build -c release --product PolySeek
  BIN=$(swift build -c release --product PolySeek --show-bin-path)/PolySeek
fi

# ---------- 3. Saml appen ----------
APP="$DIST/PolySeek.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PolySeek"
cp -R "$CACHE/$TAG/slskd-arm64" "$CACHE/$TAG/slskd-x64" "$APP/Contents/Resources/"
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>PolySeek</string>
  <key>CFBundleDisplayName</key><string>PolySeek</string>
  <key>CFBundleIdentifier</key><string>dk.polyseek.app</string>
  <key>CFBundleExecutable</key><string>PolySeek</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>0.2</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>PolySeek gemmer de albums, du henter, på Skrivebordet.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>PolySeekEngine</key><string>slskd $TAG</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"   # ad-hoc signatur (til eget brug)
lipo -info "$APP/Contents/MacOS/PolySeek" || true
du -sh "$APP" | awk '{print "  størrelse: "$1}'
echo; echo "✅ Færdig: dist/PolySeek.app (motor: slskd $TAG)"
