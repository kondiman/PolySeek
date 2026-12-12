#!/bin/bash
# Bygger PolySeek.app til Intel (x86_64) med motoren slskd indbygget.
#   ./build.sh                          → seneste slskd
#   SLSKD_VERSION=0.24.5 ./build.sh     → en bestemt version
# Resultat: dist/PolySeek.app
set -euo pipefail
cd "$(dirname "$0")"

DIST=dist; rm -rf "$DIST"; mkdir -p "$DIST"
CACHE=.slskd-cache; mkdir -p "$CACHE"
SLSKD_VERSION="${SLSKD_VERSION:-latest}"

# ---------- 1. Hent slskd til Intel ----------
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

DEST="$CACHE/$TAG/slskd-x64"
if [ ! -x "$DEST/slskd" ]; then
  URL=$(python3 - "$CACHE/release.json" <<'PY'
import json, sys
rel = json.load(open(sys.argv[1]))
for a in rel["assets"]:
    n = a["name"].lower()
    if n.endswith(".zip") and "osx-x64" in n:
        print(a["browser_download_url"]); break
PY
)
  if [ -z "$URL" ]; then echo "✗ Fandt ingen macOS-Intel-udgave af slskd $TAG"; exit 1; fi
  echo "  henter $(basename "$URL")"
  rm -rf "$DEST"; mkdir -p "$DEST"
  curl -fsSL "$URL" -o "$CACHE/slskd-x64.zip"
  unzip -q "$CACHE/slskd-x64.zip" -d "$DEST"
  chmod +x "$DEST/slskd"
fi

# ---------- 2. Byg PolySeek (Intel) ----------
echo "▶︎ Bygger PolySeek (x86_64) …"
swift build -c release --product PolySeek --arch x86_64
BIN=$(swift build -c release --product PolySeek --arch x86_64 --show-bin-path)/PolySeek

# ---------- 3. Saml appen ----------
APP="$DIST/PolySeek.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PolySeek"
strip -x "$APP/Contents/MacOS/PolySeek" || true
cp -R "$DEST" "$APP/Contents/Resources/slskd-x64"
# dock-ikonets tre tilstande: slukket, grøn (klar), rav (blinker under hentning)
cp Resources/AppIcon.png Resources/AppIconLit.png Resources/AppIconAmber.png "$APP/Contents/Resources/"

echo "▶︎ App-ikon …"
ICONSET="$DIST/AppIcon.iconset"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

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
  <key>CFBundleShortVersionString</key><string>0.4.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>PolySeek saves downloads in the folder you choose.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>PolySeek saves downloads in the folder you choose.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>PolySeek saves downloads in the folder you choose.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>dk.polyseek.link</string>
    <key>CFBundleURLSchemes</key><array><string>polyseek</string></array>
  </dict></array>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>PolySeekEngine</key><string>slskd $TAG</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"   # ad-hoc signatur (til eget brug)
lipo -info "$APP/Contents/MacOS/PolySeek" || true
du -sh "$APP" | awk '{print "  størrelse: "$1}'
echo; echo "✅ Færdig: dist/PolySeek.app (Intel, motor: slskd $TAG)"
