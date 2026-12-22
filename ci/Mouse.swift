// 测试用：模拟鼠标
// 用法：Mouse down x y / move x y / up x y / click x y / hover x y / dclick x y / rclick x y / mclick x y / scroll x y 行数 / key 键码 0 0 / ctrl 键码 0 0（按住 ⌃ 再按这个键）/ chord 键码 0 0（按住 ⌃⌥ 再按这个键）/ cmd 键码 0 0（按住 ⌘ 再按这个键）/ cmdshift 键码 0 0（按住 ⌘⇧ 再按这个键）
// （x、y 以主屏幕左上角为原点；scroll 的行数为负是往下滚）
import CoreGraphics
import Foundation

@main
enum Main {
    static func main() {
        let a = CommandLine.arguments
        let p = CGPoint(x: Double(a[2])!, y: Double(a[3])!)
        func post(_ type: CGEventType) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
        switch a[1] {
        case "down":
            post(.mouseMoved); usleep(150_000); post(.leftMouseDown)
        case "move":
            post(.leftMouseDragged)
        case "up":
            post(.leftMouseUp)
        case "click":
            post(.mouseMoved); usleep(150_000); post(.leftMouseDown); usleep(80_000); post(.leftMouseUp)
        case "dclick":
            post(.mouseMoved); usleep(150_000)
            for n in 1...2 {
                for t in [CGEventType.leftMouseDown, .leftMouseUp] {
                    let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)
                    e?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                    e?.post(tap: .cghidEventTap)
                    usleep(40_000)
                }
            }
        case "hover":
            post(.mouseMoved)
        case "rclick":
            func postR(_ type: CGEventType) {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .right)?.post(tap: .cghidEventTap)
            }
            post(.mouseMoved); usleep(150_000); postR(.rightMouseDown); usleep(80_000); postR(.rightMouseUp)
        case "mclick":
            func postM(_ type: CGEventType) {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .center)?.post(tap: .cghidEventTap)
            }
            post(.mouseMoved); usleep(150_000); postM(.otherMouseDown); usleep(80_000); postM(.otherMouseUp)
        case "scroll":
            post(.mouseMoved); usleep(150_000)
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(a[4])!, wheel2: 0, wheel3: 0)
            e?.location = p
            e?.post(tap: .cghidEventTap)
        case "key":
            let code = CGKeyCode(a[2])!
            CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)?.post(tap: .cghidEventTap)
            usleep(50_000)
            CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)?.post(tap: .cghidEventTap)
        case "cmd", "cmdshift":     // 按住 ⌘（cmdshift：⌘⇧）再按键码 a[2] 那个键
            let code = CGKeyCode(a[2])!
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
                e?.flags = a[1] == "cmd" ? .maskCommand : [.maskCommand, .maskShift]
                e?.post(tap: .cghidEventTap)
                usleep(50_000)
            }
        case "ctrl":    // 按住 ⌃ 再按键码 a[2] 那个键（⌃→ ⌃← 是切换桌面）
            let code = CGKeyCode(a[2])!
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
                e?.flags = [.maskControl]
                if (123...126).contains(code) { e?.flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
                e?.post(tap: .cghidEventTap)
                usleep(50_000)
            }
        case "chord":   // 按住 ⌃⌥ 再按键码 a[2] 那个键
            let code = CGKeyCode(a[2])!
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
                e?.flags = [.maskControl, .maskAlternate]
                // 方向键（键码 123 到 126）：真键盘按下时还带着 fn 和数字键盘两个标记，照样带上
                if (123...126).contains(code) { e?.flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
                e?.post(tap: .cghidEventTap)
                usleep(50_000)
            }
        default:
            break
        }
        usleep(60_000)
    }
}
