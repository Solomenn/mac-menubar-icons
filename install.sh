#!/bin/bash
# 在这台 Mac 上安装或更新 MenuBarIcons：
#   下载最新版 → 退出旧的 → 换掉「应用程序」里的旧版 → 用这台 Mac 自己的固定签名重新签一次 → 打开
# 为什么要自己签：GitHub 上编出来的每个版本签名都不一样，系统会把更新后的 MenuBarIcons 当成另一个程序，
#   「辅助功能」的开关看着还开着，其实对新版本无效（列表里读不到程序）。
#   每次都用同一张证书签，系统就一直认得是同一个 MenuBarIcons，开关打开一次，以后更新都有效。
# 证书只在第一次运行时生成，放在单独的钥匙串 ~/Library/Keychains/menubaricons-signing.keychain-db 里，只用来签 MenuBarIcons，
#   私钥不离开这台 Mac；以后每次更新都复用它。
# 用法：curl -fsSL https://raw.githubusercontent.com/Solomenn/mac-menubar-icons/main/install.sh | bash
#   测试用的环境变量：MBI_ZIP=本地 zip（不下载，用这个）；MBI_APPS=安装到的文件夹（默认 /Applications）；MBI_NOOPEN=1（装完不打开、也不退出正在运行的 MenuBarIcons）
set -euo pipefail
NAME="MenuBarIcons Local Signing"
KC="$HOME/Library/Keychains/menubaricons-signing.keychain-db"
KCPW="menubaricons"
APPS="${MBI_APPS:-/Applications}"
URL="https://github.com/Solomenn/mac-menubar-icons/releases/download/latest/MenuBarIcons.zip"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 1. 签名证书在不在？
#   不在 → 生成一张只能用来签代码的证书（有效期 20 年），放进新建的钥匙串
#   在 → 直接用
if [ ! -f "$KC" ]; then
  echo "第一次运行：生成签名证书"
  cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/cert.p12" -passout pass:wt
  security create-keychain -p "$KCPW" "$KC"
  security import "$TMP/cert.p12" -k "$KC" -P wt -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$KCPW" "$KC" >/dev/null
fi
security unlock-keychain -p "$KCPW" "$KC"
security set-keychain-settings "$KC"   # 不自动上锁
# 钥匙串不在搜索列表里 → 加到列表最后（原来的钥匙串都保留），codesign 才找得到证书
if ! security list-keychains -d user | grep -q "menubaricons-signing"; then
  security list-keychains -d user -s $(security list-keychains -d user | xargs) "$KC"
fi

# 2. 拿到新版本：有 MBI_ZIP 就用它，没有就从 GitHub 下载最新版
if [ -n "${MBI_ZIP:-}" ]; then cp "$MBI_ZIP" "$TMP/MenuBarIcons.zip"; else curl -fsSL -o "$TMP/MenuBarIcons.zip" "$URL"; fi
ditto -x -k "$TMP/MenuBarIcons.zip" "$TMP/unzipped"

# 3. 用固定证书重新签名
codesign --force --deep --keychain "$KC" -s "$NAME" --identifier com.solomenn.menubaricons "$TMP/unzipped/MenuBarIcons.app"
echo "签名要求：$(codesign -d -r- "$TMP/unzipped/MenuBarIcons.app" 2>&1 | grep designated)"

# 4. 退出旧的，换成新的，打开
if [ -z "${MBI_NOOPEN:-}" ]; then
  osascript -e 'quit app "MenuBarIcons"' 2>/dev/null || true
  pkill -x MenuBarIcons 2>/dev/null || true
  sleep 1
fi
mkdir -p "$APPS"
rm -rf "$APPS/MenuBarIcons.app"
mv "$TMP/unzipped/MenuBarIcons.app" "$APPS/MenuBarIcons.app"
xattr -dr com.apple.quarantine "$APPS/MenuBarIcons.app" 2>/dev/null || true
if [ -z "${MBI_NOOPEN:-}" ]; then open "$APPS/MenuBarIcons.app"; fi
echo "装好了：$APPS/MenuBarIcons.app"
