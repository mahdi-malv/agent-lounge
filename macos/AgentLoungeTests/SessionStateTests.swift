import Foundation
import Testing
@testable import AgentLounge

struct SessionReducerTests {
    private func run(_ events: [AgentEvent]) -> AgentSession {
        var session = SessionReducer.newSession(for: events[0])
        for event in events {
            SessionReducer.apply(event, to: &session)
        }
        return session
    }

    @Test func fullTurn() {
        var session = run([TestEvents.event("SessionStart", extra: ["source": "startup", "model": "claude-opus-5-5"])])
        #expect(session.state == .idle)
        #expect(session.model == "claude-opus-5-5")
        #expect(session.projectName == "my-app")
        #expect(session.host == .cmux)
        #expect(session.pid == 800)

        SessionReducer.apply(TestEvents.event("UserPromptSubmit", sentAt: 1_001), to: &session)
        #expect(session.state == .running)

        SessionReducer.apply(TestEvents.event("PreToolUse", sentAt: 1_002, extra: TestEvents.bash("npm test")), to: &session)
        #expect(session.state == .running)
        #expect(session.activity == "Running npm test")

        SessionReducer.apply(TestEvents.event("PermissionRequest", sentAt: 1_003, extra: TestEvents.bash("npm test")), to: &session)
        #expect(session.state == .needsInput)
        #expect(session.attention == "Allow Bash: npm test?")

        SessionReducer.apply(TestEvents.event("PostToolUse", sentAt: 1_004, extra: TestEvents.bash("npm test")), to: &session)
        #expect(session.state == .running)
        #expect(session.attention == nil)

        SessionReducer.apply(TestEvents.event("Stop", sentAt: 1_005, extra: ["last_assistant_message": "All tests pass.\nDetails…"]), to: &session)
        #expect(session.state == .idle)
        #expect(session.activity == nil)
        #expect(session.lastAssistantMessage == "All tests pass.\nDetails…")
        #expect(session.lastEventAt == Date(timeIntervalSince1970: 1_005))
    }

    @Test func notificationsNeedInput() {
        for type in ["permission_prompt", "idle_prompt", "elicitation_dialog"] {
            let session = run([
                TestEvents.event("Stop"),
                TestEvents.event("Notification", extra: ["notification_type": type, "message": "Claude needs you"]),
            ])
            #expect(session.state == .needsInput, "type \(type)")
            #expect(session.attention == "Claude needs you")
        }
        let other = run([TestEvents.event("Stop"), TestEvents.event("Notification", extra: ["notification_type": "auth_success"])])
        #expect(other.state == .idle)
    }

    @Test func repeatedToolFailuresBecomeError() {
        let failure = TestEvents.event("PostToolUseFailure", extra: TestEvents.bash("make").merging(["error": "exit 2\nmore"]) { _, new in new })
        var session = run([TestEvents.event("UserPromptSubmit"), failure, failure])
        #expect(session.state == .running)
        SessionReducer.apply(failure, to: &session)
        #expect(session.state == .error)
        #expect(session.attention == "Bash failed 3 times: exit 2")

        SessionReducer.apply(TestEvents.event("PostToolUse", extra: TestEvents.bash("make")), to: &session)
        #expect(session.state == .running)
        #expect(session.consecutiveToolFailures == 0)
    }

    @Test func stopFailureIsError() {
        let session = run([TestEvents.event("UserPromptSubmit"), TestEvents.event("StopFailure", extra: ["error": "rate_limit"])])
        #expect(session.state == .error)
        #expect(session.attention == "rate_limit")
    }

    @Test func compactStartKeepsRunning() {
        let session = run([
            TestEvents.event("UserPromptSubmit"),
            TestEvents.event("SessionStart", extra: ["source": "compact"]),
        ])
        #expect(session.state == .running)
    }

    @Test func subagentCount() {
        var session = run([TestEvents.event("UserPromptSubmit"), TestEvents.event("SubagentStart"), TestEvents.event("SubagentStart")])
        #expect(session.subagentCount == 2)
        SessionReducer.apply(TestEvents.event("SubagentStop"), to: &session)
        #expect(session.subagentCount == 1)
        SessionReducer.apply(TestEvents.event("Stop"), to: &session)
        #expect(session.subagentCount == 0)
    }

    @Test func keyedSubagentsTrackActivityModelAndPermissions() {
        var session = run([
            TestEvents.event("SessionStart", sentAt: 1_000, extra: ["source": "startup", "model": "claude-opus-5-5"]),
            TestEvents.event("UserPromptSubmit", sentAt: 1_001),
            TestEvents.event("PreToolUse", sentAt: 1_002, extra: [
                "tool_name": "Agent",
                "tool_input": ["subagent_type": "Explore", "description": "Audit auth flow"],
                "tool_use_id": "toolu_agent_1",
            ]),
            TestEvents.event("SubagentStart", sentAt: 1_003, extra: [
                "agent_id": "sub-1",
                "agent_type": "Explore",
                "model": "claude-haiku-5-5",
            ]),
        ])
        #expect(session.model == "claude-opus-5-5")
        #expect(session.activity == "Subagent: Audit auth flow")
        #expect(session.subagentCount == 1)
        #expect(session.subagents.count == 1)
        #expect(session.subagents[0].id == "sub-1")
        #expect(session.subagents[0].displayName == "Audit auth flow")
        #expect(session.subagents[0].type == "Explore")
        #expect(session.subagents[0].model == "claude-haiku-5-5")

        // Subagent tool call updates only the subagent, not parent model or parent activity.
        SessionReducer.apply(TestEvents.event("PreToolUse", sentAt: 1_004, extra: [
            "agent_id": "sub-1",
            "model": "claude-haiku-5-5",
            "tool_name": "Grep",
            "tool_input": ["pattern": "verifyToken"],
        ]), to: &session)
        #expect(session.model == "claude-opus-5-5")
        #expect(session.activity == "Subagent: Audit auth flow")
        #expect(session.subagents[0].activity == "Searching for “verifyToken”")

        // Permission request inside subagent surfaces needsInput on parent too.
        SessionReducer.apply(TestEvents.event("PermissionRequest", sentAt: 1_005, extra: [
            "agent_id": "sub-1",
            "tool_name": "Bash",
            "tool_input": ["command": "npm test"],
        ]), to: &session)
        #expect(session.state == .needsInput)
        #expect(session.attention == "Audit auth flow: Allow Bash: npm test?")
        #expect(session.subagents[0].state == .needsInput)

        // PostToolUse unblocks both subagent and parent.
        SessionReducer.apply(TestEvents.event("PostToolUse", sentAt: 1_006, extra: [
            "agent_id": "sub-1",
            "tool_name": "Bash",
            "tool_input": ["command": "npm test"],
        ]), to: &session)
        #expect(session.state == .running)
        #expect(session.attention == nil)
        #expect(session.subagents[0].state == .running)

        // SubagentStop removes the subagent cleanly.
        SessionReducer.apply(TestEvents.event("SubagentStop", sentAt: 1_007, extra: ["agent_id": "sub-1"]), to: &session)
        #expect(session.subagents.isEmpty)
        #expect(session.subagentCount == 0)
    }

    @Test func lastEventTimeNeverGoesBack() {
        let session = run([TestEvents.event("UserPromptSubmit", sentAt: 2_000), TestEvents.event("PreToolUse", sentAt: 1_500, extra: TestEvents.bash("ls"))])
        #expect(session.lastEventAt == Date(timeIntervalSince1970: 2_000))
    }
}

@MainActor
struct SessionStoreTests {
    @Test func eventCreatesCard() {
        let store = SessionStore()
        store.apply(TestEvents.event("PreToolUse", extra: TestEvents.bash("ls")))
        #expect(store.visibleSessions.count == 1)
        #expect(store.summary.count == 1)
        #expect(store.summary.topState == .running)
    }

    @Test func hiddenCardReturnsOnNextEvent() {
        let store = SessionStore()
        store.apply(TestEvents.event("UserPromptSubmit"))
        let id = store.sessions[0].id
        store.hide(id)
        #expect(store.visibleSessions.isEmpty)
        store.apply(TestEvents.event("Stop"))
        #expect(store.visibleSessions.count == 1)
    }

    @Test func deletedCardStaysGoneUntilSessionEnds() {
        let store = SessionStore()
        store.apply(TestEvents.event("UserPromptSubmit"))
        store.delete(store.sessions[0].id)
        store.apply(TestEvents.event("Stop"))
        #expect(store.sessions.isEmpty)

        store.apply(TestEvents.event("SessionEnd"))
        store.apply(TestEvents.event("SessionStart", extra: ["source": "resume"]))
        #expect(store.sessions.count == 1)
    }

    @Test func sessionEndRemovesCard() {
        let store = SessionStore()
        store.apply(TestEvents.event("UserPromptSubmit"))
        store.apply(TestEvents.event("UserPromptSubmit", sessionId: "other"))
        store.apply(TestEvents.event("SessionEnd"))
        #expect(store.sessions.map(\.agentSessionId) == ["other"])
    }

    @Test func summaryPicksMostUrgentState() {
        let store = SessionStore()
        store.apply(TestEvents.event("UserPromptSubmit", sessionId: "a"))
        store.apply(TestEvents.event("Stop", sessionId: "b"))
        store.apply(TestEvents.event("PermissionRequest", sessionId: "c", extra: TestEvents.bash("rm")))
        #expect(store.summary.count == 3)
        #expect(store.summary.topState == .needsInput)
    }

    /// 1 running + 5 done must not read as "Running 6".
    @Test func summaryCountsEachState() {
        let store = SessionStore()
        store.apply(TestEvents.event("UserPromptSubmit", sessionId: "run"))
        for id in ["d1", "d2", "d3", "d4", "d5"] { store.apply(TestEvents.event("Stop", sessionId: id)) }
        #expect(store.summary.counts == [StateCount(state: .running, count: 1), StateCount(state: .idle, count: 5)])
        #expect(store.summary.count == 6)
        #expect(store.summary.spokenCounts == "1 running, 5 done")
    }

    @Test func summaryOrdersByUrgencyAndSkipsEmptyStates() {
        let summary = StoreSummary(states: [.idle, .running, .error, .idle, .needsInput, .running])
        #expect(summary.counts.map(\.state) == [.needsInput, .error, .running, .idle])
        #expect(summary.counts.map(\.count) == [1, 1, 2, 2])
        #expect(StoreSummary(states: [.idle]).counts == [StateCount(state: .idle, count: 1)])
        #expect(StoreSummary(states: []).counts.isEmpty)
        #expect(StoreSummary(states: []).topState == nil)
    }
}

struct SessionGroupingTests {
    private func sampleSessions() -> [AgentSession] {
        let now = Date(timeIntervalSince1970: 10_000)
        var worktree = AgentSession(id: "3", agent: .antigravity, host: .terminal("Ghostty"), state: .running, cwd: "/worktrees/alpha-feat/", startedAt: now, lastEventAt: now, model: nil)
        worktree.projectRoot = "/code/alpha"
        return [
            AgentSession(id: "1", agent: .codex, host: .cmux, state: .idle, cwd: "/code/zeta", startedAt: now, lastEventAt: now, model: "gpt-5-codex"),
            AgentSession(id: "2", agent: .claude, host: .zed, state: .needsInput, cwd: "/code/alpha", startedAt: now, lastEventAt: now, model: "claude-opus-5-5"),
            worktree,
            AgentSession(id: "4", agent: .claude, host: .claudeApp, state: .error, cwd: "", startedAt: now, lastEventAt: now, model: "claude-opus-5-5"),
        ]
    }

    @Test func groupsByProjectAggregatingWorktrees() {
        let groups = SessionGrouper.groups(for: sampleSessions(), by: .project)
        #expect(groups.map(\.title) == ["alpha", "zeta", "Unknown project"])
        #expect(groups[0].sessions.map(\.id) == ["2", "3"])
        #expect(groups[0].subtitle == "/code/alpha")
        #expect(groups[0].sessions[1].projectName == "alpha")
    }

    @Test func groupsByAgentInCanonicalOrder() {
        let groups = SessionGrouper.groups(for: sampleSessions(), by: .agent)
        #expect(groups.map(\.agent) == [.claude, .codex, .antigravity])
        #expect(groups.map { $0.sessions.count } == [2, 1, 1])
    }

    @Test func groupsByModelWithUnknownLast() {
        let groups = SessionGrouper.groups(for: sampleSessions(), by: .model)
        #expect(groups.map(\.title) == ["claude-opus-5-5", "gpt-5-codex", "Unknown model"])
        #expect(groups[0].sessions.map(\.id) == ["2", "4"])
    }

    @Test func groupsByStatusInUrgencyOrder() {
        let groups = SessionGrouper.groups(for: sampleSessions(), by: .status)
        #expect(groups.map(\.state) == [.needsInput, .error, .running, .idle])
    }

    @Test func gitInfoResolvesRepoWorktreesBareAndSubmodules() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appending(path: "agent-lounge-git-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let canonicalTmp = tmp.resolvingSymlinksInPath().standardizedFileURL

        // 1. Regular repo + subfolder
        let repo = tmp.appending(path: "my-app")
        let sub = repo.appending(path: "packages/core")
        try fm.createDirectory(at: repo.appending(path: ".git/worktrees/feat"), withIntermediateDirectories: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        let expectedRepo = canonicalTmp.appending(path: "my-app").path
        #expect(GitInfo.projectRoot(at: repo.path) == expectedRepo)
        #expect(GitInfo.projectRoot(at: sub.path) == expectedRepo)

        // 2. Linked worktree (relative gitdir + commondir "../..")
        let wt = tmp.appending(path: "my-app-feat")
        let wtSub = wt.appending(path: "ios")
        try fm.createDirectory(at: wtSub, withIntermediateDirectories: true)
        try "gitdir: ../my-app/.git/worktrees/feat\n".write(to: wt.appending(path: ".git"), atomically: true, encoding: .utf8)
        try "../..\n".write(to: repo.appending(path: ".git/worktrees/feat/commondir"), atomically: true, encoding: .utf8)
        #expect(GitInfo.projectRoot(at: wt.path) == expectedRepo)
        #expect(GitInfo.projectRoot(at: wtSub.path) == expectedRepo)

        // 3. Submodule (.git file with gitdir, no commondir) stays rooted at submodule folder
        let submod = repo.appending(path: "libs/sub")
        let submodGitDir = repo.appending(path: ".git/modules/libs/sub")
        try fm.createDirectory(at: submod, withIntermediateDirectories: true)
        try fm.createDirectory(at: submodGitDir, withIntermediateDirectories: true)
        try "gitdir: ../../.git/modules/libs/sub\n".write(to: submod.appending(path: ".git"), atomically: true, encoding: .utf8)
        #expect(GitInfo.projectRoot(at: submod.path) == canonicalTmp.appending(path: "my-app/libs/sub").path)

        // 4. Bare repo worktree
        let bare = tmp.appending(path: "api.git")
        try fm.createDirectory(at: bare.appending(path: "worktrees/main"), withIntermediateDirectories: true)
        try "../..\n".write(to: bare.appending(path: "worktrees/main/commondir"), atomically: true, encoding: .utf8)
        let bareWt = tmp.appending(path: "api-main")
        try fm.createDirectory(at: bareWt, withIntermediateDirectories: true)
        try "gitdir: \(bare.appending(path: "worktrees/main").path)\n".write(to: bareWt.appending(path: ".git"), atomically: true, encoding: .utf8)
        #expect(GitInfo.projectRoot(at: bareWt.path) == canonicalTmp.appending(path: "api.git").path)

        // 5. Non-git directory
        let plain = tmp.appending(path: "notes")
        try fm.createDirectory(at: plain, withIntermediateDirectories: true)
        #expect(GitInfo.projectRoot(at: plain.path) == nil)
    }
}
