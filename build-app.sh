#!/bin/bash
set -e

# 获取脚本所在目录（项目根目录）
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

echo "🧹 Cleaning previous build..."
rm -rf .build

echo "🔨 Building YeMargin2..."
swift build

# 根据架构自动定位构建产物目录
ARCH_DIR=".build/arm64-apple-macosx/debug"
if [ ! -d "$ARCH_DIR" ]; then
    ARCH_DIR=$(find .build -maxdepth 3 -type d -name "debug" | head -n 1)
fi

if [ -z "$ARCH_DIR" ] || [ ! -f "$ARCH_DIR/YeMargin2" ]; then
    echo "❌ Error: Could not find built executable YeMargin2"
    exit 1
fi

APP_NAME="YeMargin2.app"
APP_PATH="$ARCH_DIR/$APP_NAME"

echo "📦 Packaging $APP_NAME..."
rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS"
cp "$ARCH_DIR/YeMargin2" "$APP_PATH/Contents/MacOS/"

cat > "$APP_PATH/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>YeMargin2</string>
    <key>CFBundleIdentifier</key>
    <string>com.yemargin.YeMargin2</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>YeMargin2</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "✅ Build complete: $APP_PATH"
