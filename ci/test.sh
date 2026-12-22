#!/bin/bash
# 测试（GitHub 的 macOS 26 机器上没有“菜单栏名单”接口，所以只测：程序能启动、菜单栏上出现小图标、
#   点小图标弹出列表、按 ⌃⌥M 在鼠标位置弹出列表、诊断信息能读出程序的菜单栏图标）。每一步截图，结果写进 shots/result.txt
set -x
cd "$(dirname "$0")/.."
S=shots
mkdir -p $S
B=build
APP=/Applications/MenuBarIcons.app
shot() { screencapture -x "$S/$1.png"; }
say() { echo "$*" | tee -a $S/result.txt; }

open build/DummyStatus.app   # 一个只有菜单栏图标的测试程序，列表里排在 Spotlight 前面（第一行）
sleep 2
open $APP
sleep 6
shot 01-start
pgrep -x MenuBarIcons >/dev/null && say "running: yes (want yes)" || say "running: no (want yes)"

$APP/Contents/MacOS/MenuBarIcons --diagnose > $S/diagnose-1.txt 2>&1
say "diagnose api line: $(grep '名单接口' $S/diagnose-1.txt) (want 找不到 on macOS 26)"
say "diagnose ax line: $(grep '^辅助功能' $S/diagnose-1.txt) (want 已打开)"
say "menu bar icons read: $(grep -c ' #[0-9]' $S/diagnose-1.txt) (want > 0)"

# 本程序自己的小图标在哪：诊断信息里 com.solomenn.menubaricons #0 那一行的位置 (x, y, 宽, 高)
read X Y < <(python3 - <<'PY'
import re
for line in open("shots/diagnose-1.txt"):
    if line.strip().startswith("com.solomenn.menubaricons #0"):
        x, y, w, h = map(float, re.search(r"\(([-\d.]+), ([-\d.]+), ([-\d.]+), ([-\d.]+)\)", line).groups())
        print(int(x + w / 2), int(y + h / 2))
        break
PY
)
say "own icon center: $X $Y (want a point on the menu bar)"

if [ -n "$X" ]; then
  $B/Mouse click $X $Y
  sleep 1.5
  shot 02-menu-from-icon
  # 列表第一行程序是 DummyStatus：点它的开关 → 设置里记下藏起 com.solomenn.dummystatus
  #   （位置是照 1024x768 屏幕上的截图量的：开关中心 819,98，名字 597,98）
  $B/Mouse click 819 98
  sleep 1
  shot 03-after-toggle-off
  say "hidden after toggle: $(defaults read com.solomenn.menubaricons hiddenBundles 2>&1 | tr -d '\n ') (want com.solomenn.dummystatus in it)"
  $B/Mouse click 819 98   # 再点一次 → 恢复显示
  sleep 1
  say "hidden after toggle back: $(defaults read com.solomenn.menubaricons hiddenBundles 2>&1 | tr -d '\n ') (want empty)"
  $B/Mouse key 53 0 0   # Esc 收起列表
  sleep 1
  # 点名字 → 按下 DummyStatus 的菜单栏图标 → 它的菜单（Alpha、Beta）弹出来 → Esc 收起 → 运行记录里有"菜单关掉了"
  $B/Mouse click $X $Y
  sleep 1.5
  $B/Mouse click 597 98
  sleep 2
  shot 04-after-click-name
  grep -q "收起 com.solomenn.dummystatus" ~/Library/Logs/MenuBarIcons.log && say "closed too early (menu still open): yes (want no)" || say "closed too early (menu still open): no (want no)"
  $B/Mouse key 53 0 0
  sleep 1.5
  shot 04b-after-esc
  grep -q "收起 com.solomenn.dummystatus（菜单关掉了）" ~/Library/Logs/MenuBarIcons.log && say "menu closed detected: yes (want yes)" || say "menu closed detected: no (want yes)"
fi

$B/Mouse move 600 400
sleep 0.3
$B/Mouse chord 46 0 0   # ⌃⌥M
sleep 1.5
shot 05-menu-from-hotkey
$B/Mouse key 53 0 0
sleep 1
shot 06-closed

pgrep -x MenuBarIcons >/dev/null && say "still running at end: yes (want yes)" || say "still running at end: no (want yes)"
$APP/Contents/MacOS/MenuBarIcons --diagnose > $S/diagnose-2.txt 2>&1
cp ~/Library/Logs/MenuBarIcons.log $S/ 2>/dev/null
log show --last 3m --predicate 'process == "MenuBarIcons"' --style compact > $S/app-log.txt 2>&1 || true
