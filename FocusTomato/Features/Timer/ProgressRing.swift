import SwiftUI
import FocusCore

/// 计时圆环。倒计时按进度填充，正计时每 60 分钟转一圈。
struct ProgressRing<Content: View>: View {
    let progress: Double
    let phase: SessionPhase
    let content: Content

    init(progress: Double, phase: SessionPhase, @ViewBuilder content: () -> Content) {
        self.progress = progress
        self.phase = phase
        self.content = content()
    }

    private var ringColor: Color {
        switch phase {
        case .work: return .accentColor
        case .shortBreak: return .green
        case .longBreak: return .blue
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.15), lineWidth: 12)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(ringColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: progress)
            content
        }
        .padding(16)
    }
}
