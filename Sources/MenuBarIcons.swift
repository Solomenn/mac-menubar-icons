// MenuBarIcons.swift —— 整个程序
//
// 做法：程序不碰图标本身，只把“哪些程序的图标要显示”这张名单交给 macOS 27（Shim.m 里的 mb_activate），
//   名单之外的图标由 macOS 自己藏起来。没有拖动图标、没有截屏、不往屏幕上盖窗口。
// 本程序退出（或崩溃）时，macOS 收回名单，所有图标恢复显示。
//
// 文件里的几部分，按运行顺序：
//   Settings      用户的设置：藏起来的程序、藏起来的系统图标（存在 UserDefaults 里）
//   Engine        算出名单，交给 macOS；名单和上次一样时什么都不做
//   Scanner       用辅助功能读出每个程序在菜单栏上的图标（名字、位置）
//   Opener        点列表里一个程序的名字时：把它的图标临时放出来，打开它的菜单，菜单关掉后再藏回去
//   RowView       列表里的一行：程序图标、名字、开关
//   AppDelegate   菜单栏上的小图标、列表、快捷键 ⌃⌥M
//   Diagnose      生成诊断信息（菜单里“复制诊断信息”，或者终端里运行 MenuBarIcons --diagnose）

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement

let ownBundleID = Bundle.main.bundleIdentifier ?? "com.solomenn.menubaricons"

/// 系统自己的几个进程：它们的图标归“系统图标”那几个开关管，名单里一直留着它们，列表里也不单独列出。
let systemHosts: Set<String> = [
    "com.apple.MenuBarAgent", "com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.TextInputMenuAgent",
]

/// 9 个系统图标：编号是 macOS 名单接口用的编号，按菜单栏上从左到右的常见顺序排。
let systemItems: [(id: Int, name: String)] = [
    (6, "Wi-Fi"), (1, "蓝牙"), (0, "电池"), (5, "声音"), (3, "显示器"), (4, "输入法"), (7, "屏幕镜像"), (8, "控制中心"), (2, "时钟"),
]

// MARK: - Settings

enum Settings {
    static let d = UserDefaults.standard

    /// 用户关掉开关的程序（bundle id）。默认是空的：新装的程序图标照常显示。
    static var hiddenBundles: Set<String> {
        get { Set(d.stringArray(forKey: "hiddenBundles") ?? []) }
        set { d.set(newValue.sorted(), forKey: "hiddenBundles") }
    }

    /// 用户关掉开关的系统图标（编号）。默认是空的。
    static var hiddenSystem: Set<Int> {
        get { Set((d.array(forKey: "hiddenSystem") as? [Int]) ?? []) }
        set { d.set(newValue.sorted(), forKey: "hiddenSystem") }
    }
}

// MARK: - Log

/// 运行记录：最近 200 行留在内存里（诊断信息里会带上），每一行也追加写进 ~/Library/Logs/MenuBarIcons.log。
enum Log {
    static var lines: [String] = []
    static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MenuBarIcons.log")
    static func add(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let line = "\(f.string(from: Date())) \(s)"
        lines.append(line)
        if lines.count > 200 { lines.removeFirst(lines.count - 200) }
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile()
            h.write((line + "\n").data(using: .utf8)!)
            try? h.close()
        } else {
            try? (line + "\n").write(to: file, atomically: true, encoding: .utf8)
        }
    }
}

// MARK: - Engine

final class Engine {
    static let shared = Engine()

    /// 正在生效的名单句柄。nil 表示现在没交名单，所有图标都显示。
    private var handle: NSObject?
    /// 正在生效的名单内容（排好序的文字），用来判断新名单和旧名单一不一样。
    private(set) var activeKey: String?
    /// 正在生效的名单：要显示的程序、要显示的系统图标。
    private(set) var activeBundles: [String] = []
    private(set) var activeSystem: [Int] = []
    /// macOS 最近一次处理名单时报的错误，没有错误时是 nil。
    private(set) var lastError: String?

    /// 点了名字、被临时放出来的程序（菜单关掉后由 Opener 拿掉）。
    var temporarilyShown: Set<String> = []
    /// 只留这一个程序的图标（加上系统图标和本程序）：临时放出来的图标还是被刘海挡住时，由 Opener 设置。
    var focusOnly: String?

    var available: Bool { mb_available() }

    /// 算出新名单并交给 macOS。
    ///   找不到接口（不是 macOS 27）→ 什么都不做
    ///   什么都不用藏 → 收回名单，所有图标显示
    ///   新名单和正在生效的一样 → 什么都不做（避免菜单栏反复重排）
    ///   不一样 → 先交新名单，再收回旧名单（这样中间不会闪一下全部显示）
    func apply(_ why: String) {
        guard available else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var bundles: Set<String>
        if let only = focusOnly {
            bundles = systemHosts.union([ownBundleID, only])
        } else {
            let hidden = Settings.hiddenBundles.subtracting(temporarilyShown)
            bundles = running.union(systemHosts).union([ownBundleID]).subtracting(hidden)
        }
        let sys = systemItems.map(\.id).filter { !Settings.hiddenSystem.contains($0) }.sorted()
        let nothingHidden = focusOnly == nil
            && running.intersection(Settings.hiddenBundles.subtracting(temporarilyShown)).isEmpty
            && sys.count == systemItems.count

        if nothingHidden {
            if handle != nil {
                mb_invalidate(handle)
                handle = nil
                activeKey = nil
                activeBundles = []
                activeSystem = []
                Log.add("收回名单（\(why)）：没有要藏的图标")
            }
            return
        }

        let sortedBundles = bundles.sorted()
        let key = sys.map(String.init).joined(separator: ",") + "|" + sortedBundles.joined(separator: ",")
        if key == activeKey { return }

        let old = handle
        let new = mb_activate(sys.map { NSNumber(value: $0) }, sortedBundles) { error in
            DispatchQueue.main.async {
                if let error {
                    Engine.shared.lastError = "\(error)"
                    Log.add("macOS 拒绝了名单：\(error)")
                } else {
                    Engine.shared.lastError = nil
                }
            }
        }
        guard let new else {
            lastError = "交名单失败：接口的方法和预想的不一样"
            Log.add(lastError!)
            return
        }
        handle = new
        activeKey = key
        activeBundles = sortedBundles
        activeSystem = sys
        if let old { mb_invalidate(old) }
        let hiddenNames = running.subtracting(bundles).sorted()
        Log.add("交名单（\(why)）：藏起来的程序 \(hiddenNames)，显示的系统图标 \(sys)")
    }

    /// 对一遍正在运行的程序和正在生效的名单，名单过时了就重新交。
    /// 有没有哪个正在运行的程序，它的图标现在的样子和开关不一致？
    ///   名单生效中，这个程序的开关开着，但名单里没有它（图标被误藏）→ 重新交名单，它的图标出现
    ///   现在没交名单，这个程序的开关关着（图标该藏却显示着）→ 交名单，它的图标藏起来
    ///   都没有 → 什么都不做
    /// 例子：16:48 交了名单 → 17:05 Snow 打开，它不在名单里，图标被 macOS 藏起来 → 这里发现少了 Snow，重新交名单 → 雪花图标出现
    /// 不能有界面的后台进程（activationPolicy 是 .prohibited）不看：它们开开关关很频繁，跟着重新交名单会让菜单栏反复重排。
    func applyIfOutdated() {
        guard available else { return }
        let running = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }.compactMap(\.bundleIdentifier))
        let hidden = Settings.hiddenBundles.subtracting(temporarilyShown)
        let wrong = activeKey == nil
            ? running.intersection(hidden)
            : running.subtracting(hidden).subtracting(activeBundles)
        if wrong.isEmpty { return }
        apply("\(wrong.sorted().joined(separator: "、")) 打开了")
    }
}

// MARK: - Scanner

/// 菜单栏上的一个图标（属于某个程序）。
struct MenuIcon {
    let pid: pid_t
    let bundle: String
    /// 图标在这个程序所有菜单栏图标里排第几个（从 0 开始）。
    let index: Int
    /// 辅助功能给出的说明文字（AXDescription / AXTitle / AXHelp），可能是空的。
    let label: String
    /// 图标在屏幕上的位置（左上角为原点，和辅助功能的坐标一样）。
    let frame: CGRect
    let element: AXUIElement
}

/// 列表里的一个程序：它的名字、程序图标，以及它在菜单栏上的图标。
struct MenuApp {
    let bundle: String
    let name: String
    let icon: NSImage?
    let items: [MenuIcon]
}

enum AX {
    static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    static func string(_ e: AXUIElement, _ name: String) -> String? {
        (attr(e, name) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func frame(_ e: AXUIElement) -> CGRect {
        var p = CGPoint.zero
        var s = CGSize.zero
        if let v = attr(e, kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() {
            AXValueGetValue(v as! AXValue, .cgPoint, &p)
        }
        if let v = attr(e, kAXSizeAttribute), CFGetTypeID(v) == AXValueGetTypeID() {
            AXValueGetValue(v as! AXValue, .cgSize, &s)
        }
        return CGRect(origin: p, size: s)
    }

    /// 一个程序在菜单栏上的图标：读它的 AXExtrasMenuBar（程序右上角那一排图标），每个子元素是一个图标。
    /// 程序没有菜单栏图标，或者 0.15 秒内没回应 → 返回空。
    static func icons(of app: NSRunningApplication) -> [MenuIcon] {
        guard let bundle = app.bundleIdentifier else { return [] }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.15)
        guard let barRef = attr(ax, "AXExtrasMenuBar"), CFGetTypeID(barRef) == AXUIElementGetTypeID() else { return [] }
        let bar = barRef as! AXUIElement
        guard let children = attr(bar, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return children.enumerated().map { i, child in
            let label = string(child, kAXDescriptionAttribute) ?? string(child, kAXTitleAttribute) ?? string(child, kAXHelpAttribute) ?? ""
            return MenuIcon(pid: app.processIdentifier, bundle: bundle, index: i, label: label, frame: frame(child), element: child)
        }
    }

    /// 图标现在能不能在屏幕上看到：
    ///   宽或高是 0 → 看不到（被系统藏起来了）
    ///   中心点不在任何屏幕上 → 看不到（挤出了菜单栏）
    ///   在带刘海的屏幕上、左边缘在刘海右侧区域的左边 → 看不到（被刘海挡住）
    ///   其他 → 看得到
    static func isVisible(_ f: CGRect) -> Bool {
        guard f.width > 0, f.height > 0, let primary = NSScreen.screens.first else { return false }
        for screen in NSScreen.screens {
            let sf = screen.frame
            let axRect = CGRect(x: sf.minX, y: primary.frame.height - sf.maxY, width: sf.width, height: sf.height)
            guard axRect.contains(CGPoint(x: f.midX, y: f.midY)) else { continue }
            if let right = screen.auxiliaryTopRightArea, f.minX < right.minX { return false }
            return true
        }
        return false
    }
}

final class Scanner {
    static let shared = Scanner()
    private let queue = DispatchQueue(label: "scanner")
    private var scanning = false
    /// 最近一次读到的列表，按程序名排好序。
    private(set) var apps: [MenuApp] = []
    /// 读完一次后调用（在主线程）。
    var onUpdate: (() -> Void)?

    /// 在后台读一遍所有正在运行的程序的菜单栏图标。上一次还没读完时不重复读。
    func refresh() {
        guard !scanning, AXIsProcessTrusted() else { return }
        scanning = true
        let running = NSWorkspace.shared.runningApplications.filter {
            guard let b = $0.bundleIdentifier else { return false }
            return !systemHosts.contains(b) && b != ownBundleID
        }
        queue.async {
            let found: [MenuApp] = running.compactMap { app in
                let items = AX.icons(of: app)
                guard !items.isEmpty, let bundle = app.bundleIdentifier else { return nil }
                return MenuApp(bundle: bundle, name: app.localizedName ?? bundle, icon: app.icon, items: items)
            }
            DispatchQueue.main.async {
                self.apps = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                self.scanning = false
                self.onUpdate?()
            }
        }
    }

    /// 同步读一个程序的图标（Opener 用）。
    func icons(ofBundle bundle: String) -> [MenuIcon] {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundle }) else { return [] }
        return AX.icons(of: app)
    }
}

// MARK: - Opener

/// 点列表里一个程序的名字时，按时间顺序：
///   1. 把这个程序加进“临时放出来”，重新交名单 → 它的图标出现在菜单栏上
///   2. 0.6 秒后读它的图标位置：看得到 → 第 4 步；看不到（被刘海挡住、挤出菜单栏）→ 第 3 步
///   3. 只留它一个程序的图标，重新交名单，0.6 秒后再读位置
///   4. 用辅助功能“按”一下这个图标 → 它的菜单弹出来
///   5. 等它的菜单关掉（见 watch：问这个图标下面有没有展开的菜单），把它从“临时放出来”里拿掉、取消“只留它一个”，重新交名单 → 图标回到原来的样子
final class Opener {
    static let shared = Opener()
    private var current: String?
    /// 每打开一次加 1：上一次打开留下的延时动作发现编号变了，就不再动手。
    private var generation = 0
    private var watchTimer: Timer?
    private var mouseMonitor: Any?

    func open(bundle: String, index: Int) {
        finish("又点了一个")
        generation += 1
        let gen = generation
        current = bundle
        let engine = Engine.shared
        engine.temporarilyShown.insert(bundle)
        engine.apply("临时放出 \(bundle)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard self.generation == gen else { return }
            let icons = Scanner.shared.icons(ofBundle: bundle)
            guard index < icons.count else {
                Log.add("打开 \(bundle)：读不到它的第 \(index) 个图标")
                self.finish("读不到图标")
                return
            }
            if AX.isVisible(icons[index].frame) {
                self.press(icons[index])
                return
            }
            Log.add("打开 \(bundle)：图标位置 \(icons[index].frame) 看不到，只留它一个")
            engine.focusOnly = bundle
            engine.apply("只留 \(bundle)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard self.generation == gen else { return }
                let again = Scanner.shared.icons(ofBundle: bundle)
                guard index < again.count else { self.finish("读不到图标"); return }
                self.press(again[index])
            }
        }
    }

    private func press(_ icon: MenuIcon) {
        AXUIElementSetMessagingTimeout(icon.element, 0.5)
        let r = AXUIElementPerformAction(icon.element, kAXPressAction as CFString)
        // 菜单弹出后，程序要一直跟着鼠标走菜单，来不及回话，所以这里常常是 -25204（等回话超时），菜单其实已经开了
        Log.add("按下 \(icon.bundle) 的第 \(icon.index) 个图标，结果 \(r.rawValue)，位置 \(icon.frame)")
        watch(icon: icon, gen: generation)
    }

    /// 这个图标下面现在有没有展开的菜单：
    ///   图标的子元素里有 AXMenu → 有（返回 true）
    ///   没有 AXMenu → 没有（返回 false）
    ///   程序 0.3 秒内没回话 → 不知道（返回 nil）
    private func menuIsOpen(_ icon: MenuIcon) -> Bool? {
        AXUIElementSetMessagingTimeout(icon.element, 0.3)
        var v: CFTypeRef?
        let r = AXUIElementCopyAttributeValue(icon.element, kAXChildrenAttribute as CFString, &v)
        if r == .noValue || r == .attributeUnsupported { return false }
        guard r == .success, let children = v as? [AXUIElement] else { return nil }
        return children.contains { AX.string($0, kAXRoleAttribute) == kAXMenuRole }
    }

    /// 等菜单关掉。每 0.3 秒问一次这个图标下面有没有展开的菜单：
    ///   问到“有” → 记下来，之后问到“没有”就收起
    ///   1.5 秒内一次“有”都没问到（有的程序点开的不是菜单，是自己画的小窗口）→ 改成等用户下一次松开鼠标或按 Esc、回车，再过 1 秒收起
    ///   不管哪种，最多等 2 分钟
    private func watch(icon: MenuIcon, gen: Int) {
        let started = Date()
        var sawMenu = false
        var fallbackArmed = false
        watchTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            guard let self, self.generation == gen else { return }
            let open = self.menuIsOpen(icon)
            let elapsed = Date().timeIntervalSince(started)
            if open == true { sawMenu = true }
            if sawMenu, open == false {
                self.finish("菜单关掉了")
            } else if !sawMenu, elapsed > 1.5, !fallbackArmed {
                fallbackArmed = true
                Log.add("问不到 \(icon.bundle) 的菜单，改成等下一次点击或按键")
                self.mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp, .keyDown]) { e in
                    if e.type == .keyDown, e.keyCode != UInt16(kVK_Escape), e.keyCode != UInt16(kVK_Return) { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        if self.generation == gen { self.finish("用户点了别处") }
                    }
                }
            } else if elapsed > 120 {
                self.finish("等了 2 分钟")
            }
        }
    }

    func finish(_ why: String) {
        watchTimer?.invalidate()
        watchTimer = nil
        if let m = mouseMonitor { NSEvent.removeMonitor(m); mouseMonitor = nil }
        guard let bundle = current else { return }
        current = nil
        Log.add("收起 \(bundle)（\(why)）")
        Engine.shared.temporarilyShown.remove(bundle)
        Engine.shared.focusOnly = nil
        Engine.shared.apply("收起 \(bundle)（\(why)）")
    }
}

// MARK: - ToggleView

/// 列表里的开关，自己画：系统的 NSSwitch 在本程序不在最前面时会画成灰色，看起来像关掉了。
///   打开：蓝色底、白色圆钮在右边；关掉：灰色底、白色圆钮在左边。点一下切换，然后调用 onChange。
final class ToggleView: NSView {
    var isOn: Bool { didSet { needsDisplay = true } }
    var onChange: ((Bool) -> Void)?

    init(frame: NSRect, isOn: Bool) {
        self.isOn = isOn
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 1, dy: 1)
        (isOn ? NSColor.systemBlue : NSColor.tertiaryLabelColor).setFill()
        NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2).fill()
        let d = track.height - 4
        let knob = NSRect(x: isOn ? track.maxX - d - 2 : track.minX + 2, y: track.minY + 2, width: d, height: d)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knob).fill()
    }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        isOn.toggle()
        onChange?(isOn)
    }
}

// MARK: - RowView

/// 列表里的一行：左边程序图标，中间名字（点名字 = 打开它的菜单），右边开关（打开 = 显示在菜单栏上）。
final class RowView: NSView {
    let titleButton = NSButton()
    let toggle: ToggleView
    var onOpen: (() -> Void)?
    var onToggle: ((Bool) -> Void)?

    init(icon: NSImage?, title: String, detail: String?, isOn: Bool, canOpen: Bool) {
        toggle = ToggleView(frame: NSRect(x: 270, y: 5, width: 34, height: 18), isOn: isOn)
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 28))
        let image = NSImageView(frame: NSRect(x: 14, y: 5, width: 18, height: 18))
        image.image = icon
        image.imageScaling = .scaleProportionallyUpOrDown
        addSubview(image)

        titleButton.frame = NSRect(x: 38, y: 3, width: 210, height: 22)
        titleButton.isBordered = false
        titleButton.alignment = .left
        titleButton.lineBreakMode = .byTruncatingTail
        let text = NSMutableAttributedString(string: title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        if let detail {
            text.append(NSAttributedString(string: "  " + detail, attributes: [
                .font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        titleButton.attributedTitle = text
        // 不能打开菜单的行（系统图标、有好几个图标的程序那一行）：名字照常显示成黑字，只是点了没反应
        titleButton.target = self
        titleButton.action = canOpen ? #selector(openClicked) : nil
        addSubview(titleButton)

        toggle.onChange = { [weak self] on in self?.onToggle?(on) }
        addSubview(toggle)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func openClicked() { onOpen?() }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate?
    var statusItem: NSStatusItem!
    let menu = NSMenu()
    var menuOpen = false
    var hotKeyRef: EventHotKeyRef?
    /// 盯着“正在运行的程序”这张表的句柄；它一释放就不再收到变化，所以要一直留着。
    var runningAppsObservation: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ note: Notification) {
        AppDelegate.shared = self
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "菜单栏图标")
            button.image?.isTemplate = true
        }
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        // 没有辅助功能权限时弹出系统的提示（只读程序列表要用；藏图标本身不需要）
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        Scanner.shared.onUpdate = { [weak self] in
            guard let self, self.menuOpen else { return }
            self.rebuild()
        }

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { n in
            let b = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? "?"
            Engine.shared.apply("\(b) 打开了")
            // 程序打开后过一会儿才挂出菜单栏图标，等 3 秒再读列表
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Scanner.shared.refresh() }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            let b = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? "?"
            Engine.shared.apply("\(b) 退出了")
            Scanner.shared.refresh()
        }
        // 纯菜单栏程序（不在程序坞里显示，例如 Snow）打开时，macOS 不发上面的“打开了”通知，
        //   但“正在运行的程序”这张表会变，所以盯着这张表：一变就对一遍名单
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            DispatchQueue.main.async { Engine.shared.applyIfOutdated() }
        }
        // 每 15 秒读一次列表，打开列表时就不用等；同时再对一遍名单，
        //   补上刚打开时还是后台进程、过一会儿才变成菜单栏程序的那些
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
            Engine.shared.applyIfOutdated()
            Scanner.shared.refresh()
        }

        registerHotKey()
        Engine.shared.apply("启动")
        Scanner.shared.refresh()
        Log.add("启动：接口\(Engine.shared.available ? "找到了" : "找不到")，辅助功能\(AXIsProcessTrusted() ? "已打开" : "没打开")")
    }

    func applicationWillTerminate(_ note: Notification) {
        Opener.shared.finish("程序退出")
    }

    // 快捷键 ⌃⌥M：在鼠标位置弹出同一张列表（菜单栏自动隐藏时也能用）
    func registerHotKey() {
        let id = EventHotKeyID(signature: OSType(0x4D42_4943), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKeyRef)
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { AppDelegate.shared?.popUpAtMouse() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// 在鼠标位置弹出列表；鼠标下面放不下整张列表时，往上挪到刚好放得下。
    /// 不把本程序放到最前面：放到最前面要等一会儿，列表弹出后才到最前面的话，系统会把列表收掉；也不抢走正在用的窗口。
    func popUpAtMouse() {
        Log.add("按了 ⌃⌥M")
        rebuild()
        var at = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(at) }) {
            at.y = max(at.y, screen.visibleFrame.minY + menu.size.height)
        }
        menu.popUp(positioning: nil, at: at, in: nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        rebuild()
        Scanner.shared.refresh()
    }

    func menuDidClose(_ menu: NSMenu) { menuOpen = false }

    /// 重新生成列表：
    ///   提示行（没有辅助功能权限、不是 macOS 27、macOS 报错）
    ///   程序：每个在菜单栏上有图标的程序一行，按名字排
    ///   系统图标：9 行，只有开关
    ///   开机自动启动、复制诊断信息、退出
    func rebuild() {
        menu.removeAllItems()
        let engine = Engine.shared

        if !engine.available {
            addInfo("这台 Mac 没有“菜单栏名单”接口（需要 macOS 27），不会藏任何图标")
        }
        if !AXIsProcessTrusted() {
            let item = NSMenuItem(title: "需要“辅助功能”权限才能列出程序，点这里打开设置", action: #selector(openAXSettings), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        if let err = engine.lastError {
            addInfo("macOS 报错：\(err)")
        }

        addInfo("程序（点名字打开它的菜单，开关决定显示还是藏起来）")
        let hidden = Settings.hiddenBundles
        let apps = Scanner.shared.apps
        if apps.isEmpty { addInfo("    还没读到，稍等一下") }
        for app in apps {
            if app.items.count == 1 {
                addRow(icon: app.icon, title: app.name, detail: nil, isOn: !hidden.contains(app.bundle), canOpen: true,
                       open: { Opener.shared.open(bundle: app.bundle, index: 0) },
                       toggle: { on in self.setHidden(app.bundle, !on) })
            } else {
                // 一个程序有好几个图标：第一行是程序本身（开关管它所有图标），下面每个图标一行（只能点名字打开）
                addRow(icon: app.icon, title: app.name, detail: "\(app.items.count) 个图标", isOn: !hidden.contains(app.bundle), canOpen: false,
                       open: {}, toggle: { on in self.setHidden(app.bundle, !on) })
                for icon in app.items {
                    let title = icon.label.isEmpty ? "图标 \(icon.index + 1)" : icon.label
                    let item = NSMenuItem(title: "        " + title, action: #selector(openSub(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = [app.bundle, icon.index] as [Any]
                    menu.addItem(item)
                }
            }
        }

        menu.addItem(.separator())
        addInfo("系统图标")
        let hiddenSys = Settings.hiddenSystem
        for sys in systemItems {
            addRow(icon: nil, title: sys.name, detail: nil, isOn: !hiddenSys.contains(sys.id), canOpen: false,
                   open: {}, toggle: { on in
                       var s = Settings.hiddenSystem
                       if on { s.remove(sys.id) } else { s.insert(sys.id) }
                       Settings.hiddenSystem = s
                       Engine.shared.apply("开关 \(sys.name)")
                   })
        }

        menu.addItem(.separator())
        let login = NSMenuItem(title: "开机自动启动", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        addInfo("在任何地方按 ⌃⌥M 也能打开这张列表")
        let diag = NSMenuItem(title: "复制诊断信息", action: #selector(copyDiagnosis), keyEquivalent: "")
        diag.target = self
        menu.addItem(diag)
        let quit = NSMenuItem(title: "退出（所有图标恢复显示）", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func addInfo(_ text: String) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func addRow(icon: NSImage?, title: String, detail: String?, isOn: Bool, canOpen: Bool,
                        open: @escaping () -> Void, toggle: @escaping (Bool) -> Void) {
        let row = RowView(icon: icon, title: title, detail: detail, isOn: isOn, canOpen: canOpen)
        row.onOpen = { [weak self] in
            self?.menu.cancelTracking()
            // 等列表收起来再按别人的图标，不然别人的菜单会被列表挡住
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { open() }
        }
        row.onToggle = toggle
        let item = NSMenuItem()
        item.view = row
        menu.addItem(item)
    }

    private func setHidden(_ bundle: String, _ hide: Bool) {
        var s = Settings.hiddenBundles
        if hide { s.insert(bundle) } else { s.remove(bundle) }
        Settings.hiddenBundles = s
        Engine.shared.apply(hide ? "藏起 \(bundle)" : "显示 \(bundle)")
    }

    @objc private func openSub(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Any], let bundle = pair[0] as? String, let index = pair[1] as? Int else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { Opener.shared.open(bundle: bundle, index: index) }
    }

    @objc private func openAXSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            Log.add("开机自动启动设置失败：\(error)")
        }
    }

    @objc private func copyDiagnosis() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Diagnose.text(), forType: .string)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

// MARK: - Diagnose

enum Diagnose {
    static func text() -> String {
        var out = ""
        let v = ProcessInfo.processInfo.operatingSystemVersion
        out += "MenuBarIcons \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")\n"
        out += "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)\n"
        out += "辅助功能：\(AXIsProcessTrusted() ? "已打开" : "没打开")\n"
        out += "名单接口：\(Engine.shared.available ? "找到了" : "找不到")\n"
        out += mb_describe()
        out += "正在生效的名单：\(Engine.shared.activeKey == nil ? "没有（所有图标显示）" : "有")\n"
        out += "  显示的系统图标：\(Engine.shared.activeSystem)\n"
        out += "  显示的程序：\(Engine.shared.activeBundles)\n"
        out += "macOS 最近的报错：\(Engine.shared.lastError ?? "没有")\n"
        out += "设置：藏起来的程序 \(Settings.hiddenBundles.sorted())，藏起来的系统图标 \(Settings.hiddenSystem.sorted())\n"
        out += "屏幕：\n"
        for s in NSScreen.screens {
            out += "  \(s.localizedName) \(s.frame) 刘海右侧区域 \(s.auxiliaryTopRightArea.map { "\($0)" } ?? "无")\n"
        }
        out += "菜单栏图标（辅助功能读到的）：\n"
        for app in NSWorkspace.shared.runningApplications {
            let icons = AX.icons(of: app)
            for i in icons {
                out += "  \(i.bundle) #\(i.index) \"\(i.label)\" \(i.frame) \(AX.isVisible(i.frame) ? "看得到" : "看不到")\n"
            }
        }
        out += "运行记录：\n" + Log.lines.joined(separator: "\n") + "\n"
        return out
    }
}

// MARK: - main

@main
struct Main {
    static func main() {
        // 终端里运行 MenuBarIcons --diagnose：打印诊断信息后退出（不交名单）
        if CommandLine.arguments.contains("--diagnose") {
            _ = NSApplication.shared
            print(Diagnose.text())
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
