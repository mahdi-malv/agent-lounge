import SwiftUI

/// Small circular brand badge for an agent (`claude`, `codex`, `antigravity`).
/// Placed at the top-left of the avatar face and in Agent group headers.
struct AgentIconBadge: View {
    let agent: AgentKind
    var size: CGFloat = 17

    var body: some View {
        ZStack {
            Circle()
                .fill(backgroundStyle)
            Canvas { context, canvasSize in
                AgentIconPainter.paint(agent, in: &context, size: canvasSize)
            }
            .padding(size * 0.16)
            Circle()
                .strokeBorder(.white.opacity(0.9), lineWidth: max(1, size * 0.075))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 0.8)
        .accessibilityHidden(true)
    }

    private var backgroundStyle: AnyShapeStyle {
        switch agent {
        case .claude:
            AnyShapeStyle(Color(red: 0.85, green: 0.47, blue: 0.34)) // #D97757
        case .codex:
            AnyShapeStyle(Color(red: 0.10, green: 0.10, blue: 0.12)) // #18181F
        case .antigravity:
            AnyShapeStyle(LinearGradient(
                colors: [Color(red: 0.23, green: 0.51, blue: 0.96), Color(red: 0.44, green: 0.30, blue: 0.93)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
        }
    }
}

/// Vector brand marks drawn in a 24 × 24 coordinate space.
enum AgentIconPainter {
    static func paint(_ agent: AgentKind, in context: inout GraphicsContext, size: CGSize) {
        context.scaleBy(x: size.width / 24, y: size.height / 24)
        switch agent {
        case .claude:
            drawClaudeSpark(&context)
        case .codex:
            drawCodexKnot(&context)
        case .antigravity:
            drawAntigravityGlyph(&context)
        }
    }

    /// Anthropic Claude starburst: 10 radiating tapered rays around center.
    private static func drawClaudeSpark(_ c: inout GraphicsContext) {
        let center = CGPoint(x: 12, y: 12)
        let rayCount = 10
        for i in 0..<rayCount {
            let angle = (Double(i) / Double(rayCount)) * .pi * 2 - .pi / 2
            let outer: Double = i.isMultiple(of: 2) ? 9.6 : 7.8
            let inner: Double = 2.0
            var ray = Path()
            ray.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
            ray.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
            c.stroke(
                ray,
                with: .color(.white),
                style: StrokeStyle(lineWidth: i.isMultiple(of: 2) ? 2.1 : 1.7, lineCap: .round)
            )
        }
        c.fill(Path(ellipseIn: CGRect(x: 9.6, y: 9.6, width: 4.8, height: 4.8)), with: .color(.white))
    }

    /// OpenAI / Codex hexagonal 6-petal blossom knot.
    private static func drawCodexKnot(_ c: inout GraphicsContext) {
        let stroke = StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
        let cx = 12.0, cy = 12.0
        for i in 0..<6 {
            let angle = Double(i) * (.pi / 3)
            var petal = Path()
            // Each petal is a rounded loop tangent to the inner hex and outer ring.
            let p0 = point(cx: cx, cy: cy, r: 3.1, angle: angle - 0.52)
            let p1 = point(cx: cx, cy: cy, r: 8.6, angle: angle - 0.42)
            let p2 = point(cx: cx, cy: cy, r: 9.2, angle: angle + 0.28)
            let p3 = point(cx: cx, cy: cy, r: 3.6, angle: angle + 0.58)
            petal.move(to: p0)
            petal.addLine(to: p1)
            petal.addQuadCurve(to: p2, control: point(cx: cx, cy: cy, r: 10.8, angle: angle - 0.08))
            petal.addLine(to: p3)
            c.stroke(petal, with: .color(.white), style: stroke)
        }
    }

    /// Antigravity floating delta-A arch mark.
    private static func drawAntigravityGlyph(_ c: inout GraphicsContext) {
        var arch = Path()
        arch.move(to: CGPoint(x: 4.8, y: 19.2))
        arch.addCurve(
            to: CGPoint(x: 12.0, y: 3.8),
            control1: CGPoint(x: 7.4, y: 11.2),
            control2: CGPoint(x: 9.6, y: 3.8)
        )
        arch.addCurve(
            to: CGPoint(x: 19.2, y: 19.2),
            control1: CGPoint(x: 14.4, y: 3.8),
            control2: CGPoint(x: 16.6, y: 11.2)
        )
        c.stroke(arch, with: .color(.white), style: StrokeStyle(lineWidth: 2.9, lineCap: .round, lineJoin: .round))

        var lift = Path()
        lift.move(to: CGPoint(x: 8.0, y: 15.6))
        lift.addQuadCurve(to: CGPoint(x: 16.0, y: 15.6), control: CGPoint(x: 12.0, y: 12.4))
        c.stroke(lift, with: .color(.white.opacity(0.92)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
    }

    private static func point(cx: Double, cy: Double, r: Double, angle: Double) -> CGPoint {
        CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
    }
}

#Preview("Agent Badges") {
    HStack(spacing: 16) {
        ForEach(AgentKind.allCases, id: \.self) { agent in
            VStack(spacing: 6) {
                AgentIconBadge(agent: agent, size: 22)
                AgentIconBadge(agent: agent, size: 17)
                Text(agent.label).font(.caption)
            }
        }
    }
    .padding()
}
