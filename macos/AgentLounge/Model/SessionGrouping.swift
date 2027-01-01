import Foundation

/// How cards are grouped in the panel.
nonisolated enum SessionGrouping: String, CaseIterable, Codable, Hashable, Sendable {
    case none
    case project
    case agent
    case model
    case status

    /// Decodes a saved value, migrating the legacy `"path"` setting to `.project`.
    static func fromStored(_ raw: String?) -> SessionGrouping {
        guard let raw else { return .none }
        if raw == "path" { return .project }
        return SessionGrouping(rawValue: raw) ?? .none
    }

    var label: String {
        switch self {
        case .none: "None"
        case .project: "Project"
        case .agent: "Agent"
        case .model: "Model"
        case .status: "Status"
        }
    }

    var symbol: String {
        switch self {
        case .none: "list.bullet"
        case .project: "folder"
        case .agent: "cpu"
        case .model: "sparkles"
        case .status: "circle.inset.filled"
        }
    }
}

/// One visual group of sessions produced by `SessionGrouper`.
nonisolated struct SessionGroup: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let agent: AgentKind?
    let state: SessionState?
    let sessions: [AgentSession]
}

/// Pure grouping logic so tests need no UI.
nonisolated enum SessionGrouper {
    static func groups(for sessions: [AgentSession], by grouping: SessionGrouping) -> [SessionGroup] {
        guard !sessions.isEmpty else { return [] }
        switch grouping {
        case .none:
            return [SessionGroup(id: "all", title: "", subtitle: nil, agent: nil, state: nil, sessions: sessions)]

        case .project:
            let buckets = Dictionary(grouping: sessions) { normalizedProjectPath(of: $0) }
            return buckets.keys.sorted { lhs, rhs in
                if lhs.isEmpty != rhs.isEmpty { return !lhs.isEmpty }
                let byTitle = projectTitle(for: lhs).localizedStandardCompare(projectTitle(for: rhs))
                if byTitle != .orderedSame { return byTitle == .orderedAscending }
                return abbreviated(lhs).localizedStandardCompare(abbreviated(rhs)) == .orderedAscending
            }.map { key in
                let items = buckets[key] ?? []
                if key.isEmpty {
                    return SessionGroup(id: "project:unknown", title: "Unknown project", subtitle: nil, agent: nil, state: nil, sessions: items)
                }
                let short = abbreviated(key)
                let title = projectTitle(for: key)
                let subtitle = short != title ? short : nil
                return SessionGroup(id: "project:\(key)", title: title, subtitle: subtitle, agent: nil, state: nil, sessions: items)
            }

        case .agent:
            let buckets = Dictionary(grouping: sessions, by: \.agent)
            return AgentKind.allCases.compactMap { agent in
                guard let items = buckets[agent], !items.isEmpty else { return nil }
                return SessionGroup(id: "agent:\(agent.rawValue)", title: agent.label, subtitle: nil, agent: agent, state: nil, sessions: items)
            }

        case .model:
            let buckets = Dictionary(grouping: sessions) { session in
                session.model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            return buckets.keys.sorted { lhs, rhs in
                if lhs.isEmpty != rhs.isEmpty { return !lhs.isEmpty }
                return lhs.localizedStandardCompare(rhs) == .orderedAscending
            }.map { key in
                let items = buckets[key] ?? []
                let title = key.isEmpty ? "Unknown model" : key
                return SessionGroup(id: "model:\(key.isEmpty ? "unknown" : key)", title: title, subtitle: nil, agent: nil, state: nil, sessions: items)
            }

        case .status:
            let buckets = Dictionary(grouping: sessions, by: \.state)
            let order = SessionState.allCases.sorted { $0.urgency > $1.urgency }
            return order.compactMap { state in
                guard let items = buckets[state], !items.isEmpty else { return nil }
                return SessionGroup(id: "status:\(state.rawValue)", title: state.label, subtitle: nil, agent: nil, state: state, sessions: items)
            }
        }
    }

    private static func normalizedProjectPath(of session: AgentSession) -> String {
        let raw = session.projectPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        if raw == "/" { return "/" }
        return raw.hasSuffix("/") ? String(raw.dropLast()) : raw
    }

    private static func projectTitle(for path: String) -> String {
        guard !path.isEmpty else { return "" }
        var folder = URL(fileURLWithPath: path).lastPathComponent
        if folder.hasSuffix(".git"), folder.count > 4 {
            folder = String(folder.dropLast(4))
        }
        return folder.isEmpty ? abbreviated(path) : folder
    }

    private static func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
