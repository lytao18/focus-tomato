#if os(macOS)
import AppKit
import SwiftUI

/// macOS 的课表导入窗口：直接用 NSWindow 管理，避免 SwiftUI Window 场景被系统
/// 恢复成隐藏窗口，或 sheet 挂上后关不掉、取消按钮失效。
@MainActor
final class ImportWindowController: NSObject, NSWindowDelegate {
    static let shared = ImportWindowController()

    private var window: NSWindow?

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    func show<Content: View>(@ViewBuilder content: () -> Content) {
        NSApp.activate(ignoringOtherApps: true)

        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: content())
        let newWindow = NSWindow(contentViewController: hosting)
        newWindow.title = "导入课表"
        newWindow.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        newWindow.setContentSize(NSSize(width: 880, height: 780))
        newWindow.minSize = NSSize(width: 760, height: 560)
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()

        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.performClose(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}
#endif
