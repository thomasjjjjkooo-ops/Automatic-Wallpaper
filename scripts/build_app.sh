#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AutoWallpaper"
BUNDLE_ID="com.local.AutoWallpaper"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "Building $APP_NAME (release)..."
cd "$ROOT_DIR"
SWIFT_FLAGS=()
if [[ -n "${SWIFTPM_DISABLE_SANDBOX:-}" ]]; then
    SWIFT_FLAGS+=(--disable-sandbox)
fi
if [[ -n "${SWIFTPM_CACHE_PATH:-}" ]]; then
    SWIFT_FLAGS+=(--cache-path "$SWIFTPM_CACHE_PATH")
fi
swift build -c release ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"}

BIN_PATH="$(swift build -c release ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"} --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>AutoWallpaper</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.2</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocationUsageDescription</key>
    <string>AutoWallpaper uses your location to automatically switch desktop wallpapers based on your configured address or geofence rules.</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>AutoWallpaper uses your location to automatically switch desktop wallpapers based on your configured address or geofence rules.</string>
</dict>
</plist>
EOF

# Localized system permission descriptions (InfoPlist.strings)
mkdir -p "$RESOURCES_DIR/Base.lproj" "$RESOURCES_DIR/en.lproj" "$RESOURCES_DIR/zh-Hans.lproj" "$RESOURCES_DIR/zh-Hant.lproj" "$RESOURCES_DIR/ja.lproj"

cat > "$RESOURCES_DIR/Base.lproj/InfoPlist.strings" <<EOF
"NSLocationUsageDescription" = "AutoWallpaper uses your location to automatically switch desktop wallpapers based on your configured address or geofence rules.";
"NSLocationWhenInUseUsageDescription" = "AutoWallpaper uses your location to automatically switch desktop wallpapers based on your configured address or geofence rules.";
EOF

cat > "$RESOURCES_DIR/en.lproj/InfoPlist.strings" <<EOF
"NSLocationUsageDescription" = "AutoWallpaper uses your location to automatically switch desktop wallpapers based on your configured address or geofence rules.";
"NSLocationWhenInUseUsageDescription" = "AutoWallpaper uses your location to automatically switch desktop wallpapers based on your configured address or geofence rules.";
EOF

cat > "$RESOURCES_DIR/zh-Hans.lproj/InfoPlist.strings" <<EOF
"NSLocationUsageDescription" = "AutoWallpaper 需要获取当前位置，以便根据您设置的地址或地理围栏条件自动切换桌面壁纸。";
"NSLocationWhenInUseUsageDescription" = "AutoWallpaper 需要获取当前位置，以便根据您设置的地址或地理围栏条件自动切换桌面壁纸。";
EOF

cat > "$RESOURCES_DIR/zh-Hant.lproj/InfoPlist.strings" <<EOF
"NSLocationUsageDescription" = "AutoWallpaper 需要取得目前位置，以便根據您設定的地址或地理圍欄條件自動切換桌面桌布。";
"NSLocationWhenInUseUsageDescription" = "AutoWallpaper 需要取得目前位置，以便根據您設定的地址或地理圍欄條件自動切換桌面桌布。";
EOF

cat > "$RESOURCES_DIR/ja.lproj/InfoPlist.strings" <<EOF
"NSLocationUsageDescription" = "AutoWallpaper は設定した住所やジオフェンス条件に応じて壁紙を自動切替するため、位置情報を使用します。";
"NSLocationWhenInUseUsageDescription" = "AutoWallpaper は設定した住所やジオフェンス条件に応じて壁紙を自動切替するため、位置情報を使用します。";
EOF

for f in "$RESOURCES_DIR"/*.lproj/InfoPlist.strings; do
    plutil -convert binary1 "$f"
done

echo "Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"
touch "$APP_BUNDLE"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE" 2>/dev/null || true

echo "Done! App bundle created at:"
echo "  $APP_BUNDLE"
echo "Run with:"
echo "  open \"$APP_BUNDLE\""
