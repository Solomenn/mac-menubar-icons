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
mkdir -p "$APP/Contents/MacOS"
lipo -create -output "$APP/Contents/MacOS/MenuBarIcons" build/arch-arm64 build/arch-x86_64
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep -s - --identifier com.solomenn.menubaricons "$APP"

swiftc -O -parse-as-library ci/Mouse.swift -o build/Mouse
