import SwiftUI

/// 截止剩余时间，每分钟自刷新（列表里直接用它，不用手动刷新页面）
struct DeadlineRemainingText: View {
    let deadline: Date
    var font: Font = .caption
    var showsDate: Bool = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let overdue = DeadlineText.isOverdue(deadline, now: now)
            VStack(alignment: .trailing, spacing: 2) {
                if showsDate {
                    Text(DeadlineText.short(deadline, now: now))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Text(DeadlineText.remaining(deadline, now: now))
                    .font(font)
                    .foregroundStyle(overdue ? Color.red : Color.secondary)
            }
        }
    }
}
