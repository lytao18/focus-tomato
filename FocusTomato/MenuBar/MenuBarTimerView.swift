#if os(macOS)
import SwiftUI
import AppKit

struct MenuBarTimerView: View {
    let viewModel: TimerViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(viewModel.displayText)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()

            Text("\(viewModel.phaseText) · \(viewModel.taskTitle)")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                if viewModel.isActive {
                    Button(viewModel.isPaused ? "继续" : "暂停") {
                        viewModel.togglePause()
                    }
                    Button("结束") {
                        viewModel.stopOrFinish()
                    }
                } else {
                    Button("开始专注") {
                        openMainWindow()
                    }
                }
            }

            Divider()

            Button("打开主界面") {
                openMainWindow()
            }
        }
        .padding(12)
        .frame(width: 230, alignment: .leading)
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
#endif
