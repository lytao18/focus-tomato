import SwiftUI
import SwiftData
import FocusCore
#if os(macOS)
import AppKit
#endif

#if os(macOS)
/// 关掉窗口/文件面板的自动恢复：上次强退时留着的“打开”面板会随下次启动复活，把整个 App 卡住。
final class FocusTomatoAppDelegate: NSObject, NSApplicationDelegate {
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { false }

    func applicationShouldRestoreSecureApplicationState(_ sender: NSApplication) -> Bool { false }

    func applicationShouldSaveSecureApplicationState(_ sender: NSApplication) -> Bool { false }
}
#endif

@main
struct FocusTomatoApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(FocusTomatoAppDelegate.self) private var appDelegate
    #endif

    private let container: ModelContainer
    @State private var viewModel: TimerViewModel

    init() {
        let schema = Schema([TaskItem.self, FocusSession.self, Semester.self, Course.self, PeriodSlot.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            container = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // 本地库损坏时退回内存库，保证能启动
            container = try! ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        }
        _viewModel = State(initialValue: TimerViewModel(context: container.mainContext))
    }

    var body: some Scene {
        #if os(macOS)
        Window("专注番茄", id: "main") {
            RootView(viewModel: viewModel)
                .modelContainer(container)
        }

        // 课表导入窗口改由 ImportWindowController 的 NSWindow 管理，避免 Window 场景被系统恢复成隐藏窗口

        MenuBarExtra {
            MenuBarTimerView(viewModel: viewModel)
        } label: {
            Text(viewModel.menuBarLabel)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(viewModel: viewModel)
                .frame(width: 380)
        }
        #else
        WindowGroup("专注番茄", id: "main") {
            RootView(viewModel: viewModel)
                .modelContainer(container)
        }
        #endif
    }
}
