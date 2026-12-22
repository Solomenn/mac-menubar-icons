// 测试用：一个只有菜单栏图标的程序（像微信、Dropbox 那样），图标是文字 Dummy，点开是一个有 Alpha、Beta 两项的菜单
import AppKit

@main
enum Main {
    static var item: NSStatusItem!
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Dummy"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Alpha", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Beta", action: nil, keyEquivalent: ""))
        item.menu = menu
        app.run()
    }
}
