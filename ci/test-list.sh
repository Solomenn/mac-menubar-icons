#!/bin/bash
# 测试名单会不会跟着纯菜单栏程序更新：用假的“菜单栏名单”接口（ci/FakeMenuBar.m）记下 MenuBarIcons 每次交的名单。
# 用法：bash ci/test-list.sh [MenuBarIcons 可执行文件的路径]；结果打印出来，有一项不对就以 1 退出
cd "$(dirname "$0")/.."
BIN=${1:-build/MenuBarIcons.app/Contents/MacOS/MenuBarIcons}
OUT=$PWD/build/fake-list.txt
D=com.solomenn.dummystatus
FAIL=0
mkdir -p build/fake/MenuBarClientCore.framework
clang -fobjc-arc -dynamiclib -framework Foundation ci/FakeMenuBar.m -o build/fake/MenuBarClientCore.framework/MenuBarClientCore || exit 1

# start 藏起来的程序：先退出两个程序，写好设置，再打开 MenuBarIcons
start() {
  pkill -x DummyStatus; pkill -x MenuBarIcons; sleep 1
  defaults write com.solomenn.menubaricons hiddenBundles -array "$1"
  : > "$OUT"
  DYLD_FRAMEWORK_PATH=$PWD/build/fake FAKE_MENUBAR_OUT=$OUT "$BIN" >/dev/null 2>&1 &
  sleep 4
}
check() { echo "$1: $2 (want $3)"; [ "$2" = "$3" ] || FAIL=1; }
in_last() { tail -1 "$OUT" | tr ',' '\n' | grep -qx "$1" && echo yes || echo no; }

# 1. 名单已经生效（访达的开关关着），再打开 DummyStatus → 4 秒内（15 秒的定时还没到）名单里要有它
start com.apple.finder
check "1 list given at start" "$([ -s "$OUT" ] && echo yes || echo no)" yes
check "1 dummy in list before it opens" "$(in_last $D)" no
open build/DummyStatus.app; sleep 4
check "1 dummy in list after it opens" "$(in_last $D)" yes
# DummyStatus 退出再打开：名单里还有它，不用重新交
N=$(wc -l < "$OUT" | tr -d ' ')
pkill -x DummyStatus; sleep 1; open build/DummyStatus.app; sleep 3
check "1 lists given for reopening" "$(( $(wc -l < "$OUT") - N ))" 0

# 2. DummyStatus 的开关关着、还没打开 → 没有名单；打开它 → 交一张没有它的名单，它的图标被藏起来
start $D
check "2 list given at start" "$([ -s "$OUT" ] && echo yes || echo no)" no
open build/DummyStatus.app; sleep 4
check "2 list given after dummy opens" "$([ -s "$OUT" ] && echo yes || echo no)" yes
check "2 dummy in list" "$(in_last $D)" no

pkill -x DummyStatus; pkill -x MenuBarIcons
defaults delete com.solomenn.menubaricons hiddenBundles
tail -8 ~/Library/Logs/MenuBarIcons.log
exit $FAIL
