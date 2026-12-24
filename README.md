<img src="icon.png" width="96" alt="MenuBarIcons 图标">

# MenuBarIcons for Mac

管理 Mac 菜单栏右边那一排图标：在一张列表里决定每个程序的图标显示还是藏起来，藏起来的图标点名字就能打开它的菜单。

本质上是这个程序不碰图标本身，只把"哪些程序的图标要显示"这张名单交给 macOS，名单之外的图标由 macOS 自己收走。它不拖动图标、不截屏、不往屏幕上盖窗口，所以菜单栏开着"自动隐藏"也能用，也不会和别的管窗口的程序（例如 WindowTabs）抢着动东西。

需要 macOS 27。

## 安装

1. 打开「终端」，粘贴这一行，按回车：

   ```
   curl -fsSL https://raw.githubusercontent.com/Solomenn/mac-menubar-icons/main/install.sh | bash
   ```

   它会下载最新版，换掉「应用程序」里的旧版，用这台 Mac 自己的一张固定证书重新签名，然后打开 MenuBarIcons。证书只在第一次运行时生成，放在 ~/Library/Keychains/menubaricons-signing.keychain-db，只用来签 MenuBarIcons。
2. 到"系统设置 > 隐私与安全性 > 辅助功能"，打开 MenuBarIcons 的开关。列表要靠这个权限才能读出哪些程序在菜单栏上有图标。

换新版本时，再运行一次同一行命令就行。

## 用法

- **打开列表**：点菜单栏上的 MenuBarIcons 小图标，或者在任何地方按 ⌃⌥M（列表在鼠标的位置弹出，菜单栏自动隐藏时也能用）。
- **显示还是藏起来**：列表里每个在菜单栏上有图标的程序一行，右边的开关打开就显示，关掉就藏起来，马上生效。设置会记住，以后这个程序再打开，图标照样藏着。新装的程序默认显示。
- **打开藏起来的图标的菜单**：点列表里程序的名字。MenuBarIcons 把这个程序的图标临时放出来，替你点一下，它的菜单就弹出来；菜单关掉后，图标再藏回去。图标放出来后还是被刘海挡住时，MenuBarIcons 会先把别的程序的图标都收起来，只留这一个，菜单关掉后再全部放回来。
- **一个程序有好几个图标**：第一行是程序本身，开关管它所有的图标；下面每个图标一行，点哪一行就打开哪个图标的菜单。
- **系统图标**：Wi-Fi、蓝牙、电池、声音、显示器、输入法、屏幕镜像、控制中心、时钟这 9 个也各有一个开关。
- **开机自动启动**：在列表下面勾选。
- **退出**：选"退出"，所有图标马上恢复显示。MenuBarIcons 意外退出时也一样，macOS 会自己把图标放回来。

## 出问题时

点列表最下面的"复制诊断信息"，把复制出来的文字贴出来。也可以在终端里运行：

```
/Applications/MenuBarIcons.app/Contents/MacOS/MenuBarIcons --diagnose
```

## 自己编译

需要 Mac 上装有 Xcode 命令行工具（终端里运行 xcode-select --install）。

```
bash ci/build.sh
open build/MenuBarIcons.app
```

## 文件

- Sources/MenuBarIcons.swift：整个程序
- Sources/Shim.h、Sources/Shim.m：连接 macOS 27 的"菜单栏名单"接口（私有框架 MenuBarClientCore）
- ci/：编译脚本和 GitHub 上的自动测试

## 致谢和许可

"菜单栏名单"接口的用法参考了开源项目 [Dimble](https://github.com/fif7y/dimble)。本项目和 Dimble 一样使用 GPL-3.0 许可。
