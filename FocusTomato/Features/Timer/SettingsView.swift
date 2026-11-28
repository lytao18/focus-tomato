import SwiftUI

struct SettingsView: View {
    let viewModel: TimerViewModel

    @AppStorage("workMinutes") private var workMinutes = 25
    @AppStorage("shortBreakMinutes") private var shortBreakMinutes = 5
    @AppStorage("longBreakMinutes") private var longBreakMinutes = 15
    @AppStorage("longBreakEvery") private var longBreakEvery = 4
    @AppStorage("autoContinue") private var autoContinue = true

    var body: some View {
        Form {
            Section("专注与休息") {
                Stepper("专注时长：\(workMinutes) 分钟", value: $workMinutes, in: 5...120, step: 5)
                Stepper("短休息：\(shortBreakMinutes) 分钟", value: $shortBreakMinutes, in: 1...30, step: 1)
                Stepper("长休息：\(longBreakMinutes) 分钟", value: $longBreakMinutes, in: 5...60, step: 5)
                Stepper("每 \(longBreakEvery) 个番茄后长休息", value: $longBreakEvery, in: 2...8, step: 1)
            }

            Section {
                Toggle("自动接续下一阶段", isOn: $autoContinue)
            } footer: {
                Text("关闭后，每个阶段结束后需要手动点击开始。")
            }
        }
        .navigationTitle("设置")
        .onChange(of: workMinutes) { _, _ in viewModel.reloadSettings() }
        .onChange(of: shortBreakMinutes) { _, _ in viewModel.reloadSettings() }
        .onChange(of: longBreakMinutes) { _, _ in viewModel.reloadSettings() }
        .onChange(of: longBreakEvery) { _, _ in viewModel.reloadSettings() }
        .onChange(of: autoContinue) { _, _ in viewModel.reloadSettings() }
    }
}
