import Foundation

/// Card state machine (PLAN §5). Pure functions, so tests need no app.
nonisolated enum SessionReducer {
    /// Consecutive tool failures before the card shows `error`.
    static let failureThreshold = 3

    static func newSession(for event: AgentEvent) -> AgentSession {
        AgentSession(
            id: event.cardID,
            agent: event.agent,
            host: event.host.hostKind,
            state: .idle,
            cwd: event.cwd ?? "",
            startedAt: event.timestamp,
            lastEventAt: event.timestamp,
            agentSessionId: event.sessionId
        )
    }

    static func apply(_ event: AgentEvent, to session: inout AgentSession) {
        session.lastEventAt = max(session.lastEventAt, event.timestamp)
        session.hostInfo = event.host
        session.host = event.host.hostKind
        if let pid = event.host.agentPID(for: event.agent) { session.pid = pid }
        if session.cwd.isEmpty, let cwd = event.cwd { session.cwd = cwd }

        if let subagentId = event.agentId, !subagentId.isEmpty {
            applySubagent(event, id: subagentId, to: &session)
            return
        }

        if let value = event.permissionMode { session.permissionMode = value }
        if let value = event.effort { session.effort = value }
        if let value = event.model { session.model = value }
        if let value = event.title, !value.isEmpty { session.title = value }
        if let value = event.transcriptPath { session.transcriptPath = value }

        switch event.kind {
        case .sessionStart(let source):
            if let cwd = event.cwd, !cwd.isEmpty { session.cwd = cwd }
            // "compact" restarts the context inside a running turn. Other sources wait for a prompt.
            if source != "compact" {
                session.state = .idle
                session.activity = nil
                session.attention = nil
            }

        case .userPromptSubmit:
            session.state = .running
            session.activity = nil
            session.attention = nil
            session.consecutiveToolFailures = 0

        case .preToolUse(let tool):
            recordSubagentHint(from: tool, in: &session)
            session.activity = ToolActivity.describe(tool)
            if let waiting = ToolActivity.waitingText(tool) {
                // AskUserQuestion / ExitPlanMode block until the user answers.
                session.state = .needsInput
                session.attention = waiting
            } else {
                session.state = .running
                session.attention = nil
            }

        case .postToolUse(let tool):
            session.consecutiveToolFailures = 0
            if session.state == .needsInput || session.state == .error {
                session.state = .running
                session.attention = nil
            }
            if session.hookTasks.apply(toolName: tool.name, input: tool.input, response: event.payload["tool_response"]) {
                session.refreshTasks()
            }

        case .postToolUseFailure(let tool, let error):
            session.consecutiveToolFailures += 1
            if session.consecutiveToolFailures >= failureThreshold {
                session.state = .error
                let reason = error?.firstLine.map { ": \($0)" } ?? ""
                session.attention = "\(tool.name) failed \(session.consecutiveToolFailures) times\(reason)"
            } else if session.state == .needsInput {
                session.state = .running
                session.attention = nil
            }

        case .permissionRequest(let tool):
            session.state = .needsInput
            session.attention = tool.briefTarget.map { "Allow \(tool.name): \($0)?" } ?? "Allow \(tool.name)?"

        case .notification(let type, let message):
            switch type {
            case "permission_prompt", "idle_prompt", "elicitation_dialog":
                session.state = .needsInput
                if let message, !message.isEmpty {
                    session.attention = message
                } else if session.attention == nil {
                    session.attention = "Waiting for your input"
                }
            default:
                break
            }

        case .subagentStart:
            session.subagentCount += 1

        case .subagentStop:
            session.subagentCount = max(session.subagents.count, session.subagentCount - 1)

        // Same facts as PostToolUse(TaskCreate/TaskUpdate); applying both is harmless.
        case .taskCreated(let id, let subject):
            if let id {
                session.hookTasks.create(id: id, subject: subject, activeForm: nil)
                session.refreshTasks()
            }

        case .taskCompleted(let id):
            if let id {
                session.hookTasks.update(id: id, status: "completed")
                session.refreshTasks()
            }

        case .stop(let lastMessage):
            session.state = .idle
            session.activity = nil
            session.attention = nil
            session.subagents.removeAll()
            session.subagentCount = 0
            session.pendingSubagentHints.removeAll()
            if let lastMessage, !lastMessage.isEmpty {
                session.lastAssistantMessage = lastMessage
            }

        case .interrupt:
            session.state = .idle
            session.activity = nil
            session.attention = nil
            session.subagents.removeAll()
            session.subagentCount = 0
            session.pendingSubagentHints.removeAll()

        case .stopFailure(let error):
            session.state = .error
            session.activity = nil
            session.attention = error?.firstLine ?? "The turn failed"

        case .preCompact:
            session.activity = "Compacting context"

        case .postCompact:
            if session.activity == "Compacting context" {
                session.activity = nil
            }

        case .cwdChanged:
            if let cwd = event.cwd, !cwd.isEmpty { session.cwd = cwd }

        case .sessionEnd, .unknown:
            break
        }
    }

    // MARK: - Subagents

    private static func recordSubagentHint(from tool: ToolCall, in session: inout AgentSession) {
        let input = tool.input
        func clean(_ key: String) -> String? { input?[key]?.stringValue?.firstLine }
        let hint: SubagentHint?
        switch tool.name {
        case "Agent", "Task":
            let type = clean("subagent_type")
            let name = clean("description") ?? clean("name")
            hint = (type != nil || name != nil) ? SubagentHint(type: type, name: name) : nil
        case "spawn_agent":
            let type = clean("agent_type") ?? clean("role")
            let name = clean("description") ?? clean("nickname") ?? clean("name")
            hint = (type != nil || name != nil) ? SubagentHint(type: type, name: name) : nil
        case "invoke_subagent":
            let type = clean("TypeName")
            let name = clean("Role")
            hint = (type != nil || name != nil) ? SubagentHint(type: type, name: name) : nil
        default:
            hint = nil
        }
        guard let hint else { return }
        session.pendingSubagentHints.append(hint)
        if session.pendingSubagentHints.count > 10 {
            session.pendingSubagentHints.removeFirst(session.pendingSubagentHints.count - 10)
        }
    }

    private static func consumeHint(matching type: String?, in session: inout AgentSession) -> SubagentHint? {
        guard !session.pendingSubagentHints.isEmpty else { return nil }
        if let type, !type.isEmpty,
           let index = session.pendingSubagentHints.firstIndex(where: { $0.type?.caseInsensitiveCompare(type) == .orderedSame }) {
            return session.pendingSubagentHints.remove(at: index)
        }
        return session.pendingSubagentHints.removeFirst()
    }

    private static func applySubagent(_ event: AgentEvent, id: String, to session: inout AgentSession) {
        func ensureIndex(type: String? = nil, name: String? = nil) -> Int {
            if let index = session.subagents.firstIndex(where: { $0.id == id }) {
                if let type, !type.isEmpty { session.subagents[index].type = type }
                if let name, !name.isEmpty { session.subagents[index].name = name }
                if let model = event.model, !model.isEmpty { session.subagents[index].model = model }
                session.subagents[index].lastEventAt = max(session.subagents[index].lastEventAt, event.timestamp)
                return index
            }
            let resolvedType = (type?.isEmpty == false ? type : nil) ?? event.agentType
            let hint = (name?.isEmpty == false) ? nil : consumeHint(matching: resolvedType, in: &session)
            let resolvedName = (name?.isEmpty == false ? name : nil) ?? hint?.name
            let subagent = AgentSubagent(
                id: id,
                type: resolvedType ?? hint?.type,
                name: resolvedName,
                state: .running,
                model: event.model,
                startedAt: event.timestamp,
                lastEventAt: event.timestamp
            )
            session.subagents.append(subagent)
            session.subagentCount = max(session.subagentCount + 1, session.subagents.count)
            return session.subagents.count - 1
        }

        func syncParentAfterSubagentUnblocked() {
            guard session.state == .needsInput else { return }
            if let waiting = session.subagents.first(where: { $0.state == .needsInput }) {
                session.attention = "\(waiting.displayName): \(waiting.attention ?? "Waiting for your input")"
            } else {
                session.state = .running
                session.attention = nil
            }
        }

        switch event.kind {
        case .subagentStart(let type, let name):
            let index = ensureIndex(type: type, name: name)
            session.subagents[index].state = .running
            session.subagents[index].attention = nil
            if session.state == .idle { session.state = .running }

        case .subagentStop, .stop, .interrupt:
            let wasWaiting = session.subagents.first(where: { $0.id == id })?.state == .needsInput
            let beforeCount = session.subagents.count
            session.subagents.removeAll { $0.id == id }
            if session.subagents.count < beforeCount || session.subagentCount > session.subagents.count {
                session.subagentCount = max(session.subagents.count, session.subagentCount - 1)
            }
            if wasWaiting { syncParentAfterSubagentUnblocked() }

        case .preToolUse(let tool):
            let index = ensureIndex()
            let wasWaiting = session.subagents[index].state == .needsInput
            session.subagents[index].activity = ToolActivity.describe(tool)
            if let waiting = ToolActivity.waitingText(tool) {
                session.subagents[index].state = .needsInput
                session.subagents[index].attention = waiting
                session.state = .needsInput
                session.attention = "\(session.subagents[index].displayName): \(waiting)"
            } else {
                session.subagents[index].state = .running
                session.subagents[index].attention = nil
                if wasWaiting { syncParentAfterSubagentUnblocked() }
                if session.state == .idle { session.state = .running }
            }

        case .postToolUse:
            let index = ensureIndex()
            let wasWaiting = session.subagents[index].state == .needsInput
            session.subagents[index].consecutiveToolFailures = 0
            if session.subagents[index].state == .needsInput || session.subagents[index].state == .error {
                session.subagents[index].state = .running
                session.subagents[index].attention = nil
            }
            if wasWaiting { syncParentAfterSubagentUnblocked() }

        case .postToolUseFailure(let tool, let error):
            let index = ensureIndex()
            let wasWaiting = session.subagents[index].state == .needsInput
            session.subagents[index].consecutiveToolFailures += 1
            if session.subagents[index].consecutiveToolFailures >= failureThreshold {
                session.subagents[index].state = .error
                let reason = error?.firstLine.map { ": \($0)" } ?? ""
                session.subagents[index].attention = "\(tool.name) failed \(session.subagents[index].consecutiveToolFailures) times\(reason)"
            } else if session.subagents[index].state == .needsInput {
                session.subagents[index].state = .running
                session.subagents[index].attention = nil
            }
            if wasWaiting { syncParentAfterSubagentUnblocked() }

        case .permissionRequest(let tool):
            let index = ensureIndex()
            let prompt = tool.briefTarget.map { "Allow \(tool.name): \($0)?" } ?? "Allow \(tool.name)?"
            session.subagents[index].state = .needsInput
            session.subagents[index].attention = prompt
            session.state = .needsInput
            session.attention = "\(session.subagents[index].displayName): \(prompt)"

        case .notification(let type, let message):
            switch type {
            case "permission_prompt", "idle_prompt", "elicitation_dialog":
                let index = ensureIndex()
                let text = (message?.isEmpty == false ? message! : nil)
                    ?? session.subagents[index].attention
                    ?? "Waiting for your input"
                session.subagents[index].state = .needsInput
                session.subagents[index].attention = text
                session.state = .needsInput
                session.attention = "\(session.subagents[index].displayName): \(text)"
            default:
                break
            }

        case .stopFailure(let error):
            let index = ensureIndex()
            let wasWaiting = session.subagents[index].state == .needsInput
            session.subagents[index].state = .error
            session.subagents[index].activity = nil
            session.subagents[index].attention = error?.firstLine ?? "The turn failed"
            if wasWaiting { syncParentAfterSubagentUnblocked() }

        case .preCompact:
            let index = ensureIndex()
            session.subagents[index].activity = "Compacting context"

        case .postCompact:
            let index = ensureIndex()
            if session.subagents[index].activity == "Compacting context" {
                session.subagents[index].activity = nil
            }

        case .sessionStart, .userPromptSubmit, .taskCreated, .taskCompleted, .cwdChanged, .sessionEnd, .unknown:
            _ = ensureIndex()
        }
    }
}
