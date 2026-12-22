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
  $B/Mouse key 53 0 0   # Esc 收起列表
  sleep 1
fi

$B/Mouse move 600 400
sleep 0.3
$B/Mouse chord 46 0 0   # ⌃⌥M
sleep 1.5
shot 03-menu-from-hotkey
$B/Mouse key 53 0 0
sleep 1
shot 04-closed

pgrep -x MenuBarIcons >/dev/null && say "still running at end: yes (want yes)" || say "still running at end: no (want yes)"
log show --last 2m --predicate 'process == "MenuBarIcons"' --style compact > $S/app-log.txt 2>&1 || true
