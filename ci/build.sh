#!/bin/bash
# 编译 MenuBarIcons.app（Apple 芯片和 Intel 芯片的 Mac 都能运行），再编译测试工具
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build && mkdir -p build

for ARCH in arm64 x86_64; do
  clang -fobjc-arc -O2 -target "$ARCH-apple-macos13" -c Sources/Shim.m -o "build/shim-$ARCH.o"
  swiftc -O -parse-as-library -target "$ARCH-apple-macos13" -import-objc-header Sources/Shim.h \
    Sources/MenuBarIcons.swift "build/shim-$ARCH.o" -o "build/arch-$ARCH"
done

APP=build/MenuBarIcons.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create -output "$APP/Contents/MacOS/MenuBarIcons" build/arch-arm64 build/arch-x86_64
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # 图标
codesign --force --deep -s - --identifier com.solomenn.menubaricons "$APP"

swiftc -O -parse-as-library ci/Mouse.swift -o build/Mouse

# 测试用：把 DummyStatus 包成一个正经的 .app（列表只列有 bundle id 的程序）
swiftc -O -parse-as-library ci/DummyStatus.swift -o build/DummyStatus
mkdir -p build/DummyStatus.app/Contents/MacOS
cp build/DummyStatus build/DummyStatus.app/Contents/MacOS/DummyStatus
cat > build/DummyStatus.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DummyStatus</string>
<key>CFBundleIdentifier</key><string>com.solomenn.dummystatus</string>
<key>CFBundleName</key><string>DummyStatus</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force -s - build/DummyStatus.app
