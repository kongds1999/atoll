import Foundation

struct BoardColumnGroup: Equatable, Identifiable {
    var statuses: [TaskStatus]
    var collapsed: Bool

    var id: String {
        let prefix = collapsed ? "stack" : "column"
        return prefix + ":" + statuses.map(\.rawValue).joined(separator: "-")
    }
}

enum BoardColumns {
    static func groups(
        count: (TaskStatus) -> Int,
        expandedEmpty: Set<TaskStatus> = []
    ) -> [BoardColumnGroup] {
        var groups: [BoardColumnGroup] = []
        var collapsedEmpty: [TaskStatus] = []
        for status in TaskStatus.boardOrder {
            if count(status) == 0 && !expandedEmpty.contains(status) {
                collapsedEmpty.append(status)
            } else {
                groups.append(BoardColumnGroup(statuses: [status], collapsed: false))
            }
        }
        if !collapsedEmpty.isEmpty {
            groups.append(BoardColumnGroup(statuses: collapsedEmpty, collapsed: true))
        }
        return groups
    }

    static func islandSplit(count: (TaskStatus) -> Int) -> (open: [TaskStatus], empty: [TaskStatus]) {
        var open: [TaskStatus] = []
        var empty: [TaskStatus] = []
        for status in TaskStatus.boardOrder {
            if count(status) == 0 {
                empty.append(status)
            } else {
                open.append(status)
            }
        }
        return (open, empty)
    }
}
