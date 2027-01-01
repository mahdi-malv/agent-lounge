import SwiftUI

/// One card: compact row, plus details when expanded (PLAN §4).
struct TileView: View {
    let session: AgentSession
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onFocus: () -> Void
    let onHide: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                AvatarView(
                    state: session.state,
                    color: ProjectPalette.color(for: session.projectName),
                    agent: session.agent,
                    phase: ProjectPalette.phase(for: session.id)
                )
                .frame(width: 44, height: 52)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(session.displayTitle)
                            .font(.system(.body, weight: .semibold))
                            .lineLimit(1)
                        HostBadge(text: session.hostBadgeText)
                            .layoutPriority(1)
                        if session.subagents.isEmpty, session.subagentCount > 0 {
                            SubagentCountBadge(count: session.subagentCount)
                                .layoutPriority(1)
                        }
                    }
                    Text(InlineMarkdown.text(session.subtitle))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    ProgressRow(session: session)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 1) {
                    TileIconButton(systemImage: "arrow.up.forward.square", help: "Focus session", action: onFocus)
                    TileIconButton(systemImage: "eye.slash", help: "Hide until the next event", action: onHide)
                    TileIconButton(systemImage: "xmark", help: "Remove card for this session", action: onDelete)
                }
            }

            if !isExpanded, !session.subagents.isEmpty {
                NestedSubagentList(subagents: session.subagents)
                    .padding(.top, 8)
            }

            if isExpanded {
                TileDetailsView(session: session)
                    .padding(.top, 10)
                    .transition(.opacity)
            }
        }
        .padding(10)
        .background { TileBackground(state: session.state, isHovering: isHovering) }
        .contentShape(.rect(cornerRadius: PanelMetrics.tileCornerRadius))
        .onTapGesture(perform: onToggleExpand)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(session.displayTitle), \(session.state.label)")
        .accessibilityAction(named: isExpanded ? "Collapse" : "Expand", onToggleExpand)
    }
}

private struct TileBackground: View {
    let state: SessionState
    let isHovering: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelMetrics.tileCornerRadius, style: .continuous)
        switch state {
        case .needsInput:
            shape.fill(state.tint.opacity(0.14))
                .overlay {
                    if reduceMotion {
                        shape.strokeBorder(state.tint.opacity(0.8), lineWidth: 1.5)
                    } else {
                        shape.strokeBorder(state.tint, lineWidth: 1.5)
                            .phaseAnimator([0.35, 0.9]) { border, opacity in
                                border.opacity(opacity)
                            } animation: { _ in
                                .easeInOut(duration: 0.9)
                            }
                    }
                }
        case .error:
            shape.fill(state.tint.opacity(0.10))
                .overlay { shape.strokeBorder(state.tint.opacity(0.5), lineWidth: 1) }
        case .running, .idle:
            shape.fill(Color.primary.opacity(isHovering ? 0.09 : 0.055))
        }
    }
}

struct ProgressRow: View {
    let session: AgentSession

    var body: some View {
        let tint = session.state.tint
        if let progress = session.progress {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("\(progress.done)/\(progress.total)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                    if let label = progress.label {
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                LoungeProgressBar(fraction: progress.fraction, tint: tint)
            }
        } else if session.state == .running {
            LoungeProgressBar(fraction: nil, tint: tint)
                .padding(.top, 4)
        }
    }
}

struct HostBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

struct SubagentCountBadge: View {
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 9, weight: .semibold))
            Text("\(count)")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(.secondary)
        .fixedSize()
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
        .help("\(count) running \(count == 1 ? "subagent" : "subagents")")
    }
}

private struct NestedSubagentList: View {
    let subagents: [AgentSubagent]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(subagents) { subagent in
                HStack(spacing: 6) {
                    Circle()
                        .fill(subagent.state.tint)
                        .frame(width: 6, height: 6)
                    Text(subagent.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                        .lineLimit(1)
                        .layoutPriority(1)
                    Text(InlineMarkdown.text(subagent.subtitle))
                        .font(.caption)
                        .foregroundStyle(subagent.state == .needsInput ? subagent.state.tint : .secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(subagent.state == .needsInput ? subagent.state.tint.opacity(0.14) : Color.primary.opacity(0.045))
                )
            }
        }
        .padding(.leading, 14)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.primary.opacity(0.16))
                .frame(width: 2)
                .padding(.leading, 5)
                .padding(.vertical, 2)
        }
    }
}

struct TileIconButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 18)
                .foregroundStyle(isHovering ? .primary : .secondary)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(isHovering ? 0.10 : 0))
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { isHovering = $0 }
    }
}

#Preview("Tiles") {
    let sessions = MockSessions.make()
    return ScrollView {
        VStack(spacing: 8) {
            ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                TileView(
                    session: session,
                    isExpanded: index == 0,
                    onToggleExpand: {},
                    onFocus: {},
                    onHide: {},
                    onDelete: {}
                )
            }
        }
        .padding(10)
    }
    .frame(width: PanelMetrics.width, height: 700)
}
