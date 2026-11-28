import SwiftUI
import FocusCore

struct TimerView: View {
    let viewModel: TimerViewModel
    @State private var showStartSheet = false
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VStack(spacing: 26) {
                header
                ring
                controls
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("专注")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    #if os(macOS)
                    SettingsLink {
                        Image(systemName: "gearshape")
                    }
                    #else
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    #endif
                }
            }
            .sheet(isPresented: $showStartSheet) {
                StartSheet(viewModel: viewModel)
            }
            #if os(iOS)
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    SettingsView(viewModel: viewModel)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { showSettings = false }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
            #endif
            .task {
                viewModel.startClock()
                viewModel.refreshToday()
            }
            .onChange(of: scenePhase) { _, newValue in
                if newValue == .active {
                    viewModel.refreshToday()
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text(viewModel.taskTitle)
                .font(.title3.weight(.medium))
            if let deadlineText = viewModel.deadlineText {
                Text(deadlineText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text(viewModel.todaySummaryText)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var ring: some View {
        ProgressRing(progress: viewModel.progress, phase: viewModel.phase) {
            VStack(spacing: 6) {
                Text(viewModel.displayText)
                    .font(.system(size: 50, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(viewModel.phaseText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 330, height: 330)
    }

    @ViewBuilder
    private var controls: some View {
        if viewModel.isActive {
            HStack(spacing: 12) {
                Button(viewModel.isPaused ? "继续" : "暂停") {
                    viewModel.togglePause()
                }
                .buttonStyle(.borderedProminent)

                if viewModel.mode == .countdown {
                    Button("跳过") { viewModel.skipPhase() }
                        .buttonStyle(.bordered)
                }

                Button("结束") { viewModel.stopOrFinish() }
                    .buttonStyle(.bordered)

                Button("放弃", role: .destructive) { viewModel.abandon() }
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
        } else {
            Button {
                showStartSheet = true
            } label: {
                Label("开始专注", systemImage: "play.fill")
                    .frame(minWidth: 150)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}
