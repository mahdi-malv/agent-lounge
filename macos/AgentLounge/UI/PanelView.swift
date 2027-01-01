import SwiftUI

struct PanelActions {
    var toggleMute: () -> Void
    var togglePin: () -> Void
    var openSettings: () -> Void
    var close: () -> Void
}

/// Root view of the panel. Reports its natural height so the window can fit it.
struct PanelView: View {
    let store: SessionStore
    let preferences: Preferences
    let usage: UsageMonitor
    let layout: PanelLayout
    let actions: PanelActions
    let onHeightChange: (CGFloat) -> Void

    @State private var expandedIDs: Set<AgentSession.ID> = []
    @State private var collapsedGroupIDs: Set<String> = []
    @State private var listHeight: CGFloat = 0

    var body: some View {
        let sessions = store.visibleSessions
        VStack(spacing: 0) {
            PanelHeader(
                count: sessions.count,
                topState: store.summary.topState,
                groupBy: preferences.groupBy,
                isMuted: preferences.isMuted,
                isPinned: preferences.isPinned,
                onSelectGrouping: { grouping in
                    withAnimation(.snappy(duration: 0.2)) {
                        preferences.groupBy = grouping
                        collapsedGroupIDs.removeAll()
                    }
                },
                actions: actions
            )
            if preferences.showsUsage {
                UsageBar(usages: usage.usages, claudeEnabled: preferences.claudeUsageEnabled) {
                    preferences.claudeUsageEnabled = true
                }
            }
            if sessions.isEmpty {
                EmptyLoungeView(openSettings: actions.openSettings)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 8) {
                        if preferences.groupBy == .none {
                            ForEach(sessions) { session in
                                tileRow(for: session)
                            }
                        } else {
                            let groups = SessionGrouper.groups(for: sessions, by: preferences.groupBy)
                            ForEach(groups) { group in
                                let isCollapsed = collapsedGroupIDs.contains(group.id)
                                GroupSectionHeader(
                                    group: group,
                                    grouping: preferences.groupBy,
                                    isCollapsed: isCollapsed,
                                    onToggle: { toggleGroup(group.id) }
                                )
                                if !isCollapsed {
                                    ForEach(group.sessions) { session in
                                        tileRow(for: session)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        listHeight = height
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(listHeight, layout.maxListHeight))
            }
        }
        .frame(width: PanelMetrics.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            onHeightChange(height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay {
            RoundedRectangle(cornerRadius: PanelMetrics.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
    }

    @ViewBuilder
    private func tileRow(for session: AgentSession) -> some View {
        TileView(
            session: session,
            isExpanded: expandedIDs.contains(session.id),
            onToggleExpand: { toggleExpanded(session.id) },
            onFocus: { store.focus(session.id) },
            onHide: { store.hide(session.id) },
            onDelete: { store.delete(session.id) }
        )
    }

    private func toggleExpanded(_ id: AgentSession.ID) {
        withAnimation(.snappy(duration: 0.25)) {
            if expandedIDs.contains(id) {
                expandedIDs.remove(id)
            } else {
                expandedIDs.insert(id)
            }
        }
    }

    private func toggleGroup(_ id: String) {
        withAnimation(.snappy(duration: 0.2)) {
            if collapsedGroupIDs.contains(id) {
                collapsedGroupIDs.remove(id)
            } else {
                collapsedGroupIDs.insert(id)
            }
        }
    }
}

struct PanelHeader: View {
    let count: Int
    let topState: SessionState?
    let groupBy: SessionGrouping
    let isMuted: Bool
    let isPinned: Bool
    let onSelectGrouping: (SessionGrouping) -> Void
    let actions: PanelActions

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(topState?.tint ?? Color.secondary)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text("Agent Lounge")
                .font(.headline)
            Text("\(count)")
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            GroupMenuButton(selection: groupBy, onSelect: onSelectGrouping)
            HeaderButton(
                systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                help: isMuted ? "Unmute sounds" : "Mute sounds",
                action: actions.toggleMute
            )
            HeaderButton(
                systemImage: isPinned ? "pin.fill" : "pin",
                help: isPinned ? "Unpin panel" : "Pin panel (float on top)",
                isActive: isPinned,
                action: actions.togglePin
            )
            HeaderButton(systemImage: "gearshape", help: "Settings", action: actions.openSettings)
            HeaderButton(systemImage: "xmark", help: "Close", action: actions.close)
        }
        .padding(.horizontal, 14)
        .frame(height: PanelMetrics.headerHeight)
        .contentShape(.rect)
        // Drag the pinned panel by its header.
        .gesture(WindowDragGesture(), including: isPinned ? .all : .subviews)
    }
}

private struct GroupMenuButton: View {
    let selection: SessionGrouping
    let onSelect: (SessionGrouping) -> Void

    @State private var isHovering = false

    var body: some View {
        Menu {
            ForEach(SessionGrouping.allCases, id: \.self) { grouping in
                Button {
                    onSelect(grouping)
                } label: {
                    HStack {
                        Label(grouping.label, systemImage: grouping.symbol)
                        if grouping == selection {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "rectangle.3.group")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 24)
                .foregroundStyle(selection != .none ? AnyShapeStyle(.tint) : AnyShapeStyle(isHovering ? .primary : .secondary))
                .background(
                    Circle().fill(Color.primary.opacity(isHovering ? 0.10 : 0))
                )
                .contentShape(.rect)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(selection == .none ? "Group sessions" : "Grouped by \(selection.label)")
        .accessibilityLabel(selection == .none ? "Group sessions" : "Grouped by \(selection.label)")
        .onHover { isHovering = $0 }
    }
}

private struct GroupSectionHeader: View {
    let group: SessionGroup
    let grouping: SessionGrouping
    let isCollapsed: Bool
    let onToggle: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 10)
                if let agent = group.agent {
                    AgentIconBadge(agent: agent, size: 15)
                } else if let state = group.state {
                    Circle()
                        .fill(state.tint)
                        .frame(width: 8, height: 8)
                } else {
                    Image(systemName: grouping.symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Text(group.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)
                if let subtitle = group.subtitle {
                    Text(subtitle)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Text("\(group.sessions.count)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(isHovering ? 0.06 : 0))
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .padding(.top, 2)
    }
}

private struct HeaderButton: View {
    let systemImage: String
    let help: String
    var isActive = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 24)
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(isHovering ? .primary : .secondary))
                .background(
                    Circle().fill(Color.primary.opacity(isHovering ? 0.10 : 0))
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { isHovering = $0 }
    }
}

private struct EmptyLoungeView: View {
    var openSettings: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            AvatarView(state: .idle, color: ProjectPalette.colors[4])
                .frame(width: 44, height: 52)
            Text("No agents running")
                .font(.headline)
            Text("Sessions show up here when Claude Code, Codex, or Antigravity starts. The agents need the Agent Lounge hooks.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Hooks and Settings…", action: openSettings)
                .controlSize(.small)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 24)
    }
}
