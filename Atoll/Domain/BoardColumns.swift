import Foundation

struct BoardColumnGroup: Equatable, Identifiable {
    var statuses: [TaskStatus]
    var collapsed: Bool

    var id: String {
        let prefix = collapsed ? "stack" : "column"
        return prefix + ":" + statuses.map(\.rawValue).joined(separator: "-")
    }
}

struct BoardColumns {
    // Untouched columns follow their contents. A user's choice survives task updates.
    private var expansion: [TaskStatus: Bool] = [:]

    func isExpanded(_ status: TaskStatus, count: Int) -> Bool {
        expansion[status] ?? (count > 0)
    }

    mutating func toggle(_ status: TaskStatus, count: Int) {
        expansion[status] = !isExpanded(status, count: count)
    }

    func groups(count: (TaskStatus) -> Int) -> [BoardColumnGroup] {
        var groups: [BoardColumnGroup] = []
        var collapsed: [TaskStatus] = []
        for status in TaskStatus.boardOrder {
            if isExpanded(status, count: count(status)) {
                groups.append(BoardColumnGroup(statuses: [status], collapsed: false))
            } else {
                collapsed.append(status)
            }
        }
        if !collapsed.isEmpty {
            groups.append(BoardColumnGroup(statuses: collapsed, collapsed: true))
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
