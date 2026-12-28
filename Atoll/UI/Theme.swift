import SwiftUI

enum AtollTheme {
    static func color(for status: TaskStatus) -> Color {
        switch status {
        case .queued: Color(nsColor: .systemGray)
        case .inProgress: Color(nsColor: .systemBlue)
        case .forReview: Color(nsColor: .systemOrange)
        case .done: Color(nsColor: .systemGreen)
        case .canceled: Color(nsColor: .systemGray).opacity(0.7)
        }
    }

    static let cardRadius: CGFloat = 14
    static let islandRadius: CGFloat = 18
}

struct StatusDot: View {
    var status: TaskStatus
    var body: some View {
        Circle()
            .fill(AtollTheme.color(for: status))
            .frame(width: 7, height: 7)
    }
}

struct NumberBadge: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}
