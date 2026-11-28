import SwiftUI
import FocusCore

struct RootView: View {
    let viewModel: TimerViewModel

    var body: some View {
        TabView {
            TimerView(viewModel: viewModel)
                .tabItem { Label("专注", systemImage: "timer") }

            TaskListView(viewModel: viewModel)
                .tabItem { Label("待办", systemImage: "checklist") }

            CalendarView()
                .tabItem { Label("日历", systemImage: "calendar") }

            TimetableTabView()
                .tabItem { Label("课表", systemImage: "square.grid.3x3") }

            StatsView()
                .tabItem { Label("统计", systemImage: "chart.bar.fill") }
        }
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 680)
        #endif
    }
}
