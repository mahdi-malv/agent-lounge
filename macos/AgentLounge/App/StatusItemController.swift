import AppKit
import Observation

/// Menu-bar icon: couch with a colored count for each visible state.
/// Left click toggles the panel. Right click (or control-click) opens the menu.
final class StatusItemController: NSObject {
    struct Anchor {
        let frame: NSRect
        let screen: NSScreen?
    }

    var onPrimaryClick: (() -> Void)?
    var menuProvider: (() -> NSMenu)?

    private let store: SessionStore
    private let statusItem: NSStatusItem
    private var observation: Task<Void, Never>?

    init(store: SessionStore) {
        self.store = store
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configureButton()
        observeStore()
    }

    /// Status-item button frame in screen coordinates.
    var anchor: Anchor? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        return Anchor(frame: frame, screen: window.screen)
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        render(store.summary)
    }

    private func observeStore() {
        let store = store
        observation = Task { [weak self] in
            for await summary in Observations({ store.summary }) {
                self?.render(summary)
            }
        }
    }

    private func render(_ summary: StoreSummary) {
        guard let button = statusItem.button else { return }
        let detail = summary.count == 0 ? "no agents" : summary.spokenCounts
        let label = "Agent Lounge, \(detail)"
        button.image = Self.couchImage(summary)
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    private static func couchImage(_ summary: StoreSummary) -> NSImage? {
        guard !summary.counts.isEmpty else {
            let image = NSImage(systemSymbolName: "sofa.fill", accessibilityDescription: "Agent Lounge")
            image?.isTemplate = true
            return image
        }

        // Keep the visual order stable independently of the panel's urgency order.
        let counts = SessionState.allCases.compactMap { state in
            summary.counts.first { $0.state == state }
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        let gap: CGFloat = 2
        let digitWidth = ceil(("0" as NSString).size(withAttributes: [.font: font]).width)
        let rowWidth = counts.reduce(CGFloat.zero) { $0 + digitWidth * CGFloat(String($1.count).count) }
            + gap * CGFloat(counts.count - 1)
        let width = max(24, rowWidth + 12)

        return NSImage(size: NSSize(width: width, height: 18), flipped: false) { _ in
            // A dark inset keeps the same digit colors legible over light and dark wallpapers.
            let frame = NSColor(white: 0.94, alpha: 1)
            let inset = NSColor(white: 0.11, alpha: 1)
            func rounded(_ rect: NSRect, _ radius: CGFloat, _ color: NSColor) {
                color.setFill()
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            }
            rounded(NSRect(x: 2, y: 2, width: width - 4, height: 16), 4, frame)
            rounded(NSRect(x: 3.5, y: 4.5, width: width - 7, height: 12), 2.5, inset)
            for x in [0, width - 4] {
                rounded(NSRect(x: x, y: 2, width: 4, height: 9), 2, frame)
                rounded(NSRect(x: x == 0 ? 3 : width - 5, y: 0, width: 2, height: 3), 0.5, frame)
            }

            var x = (width - rowWidth) / 2
            for item in counts {
                let text = String(item.count) as NSString
                let color: NSColor = switch item.state {
                case .running: .systemGreen
                case .needsInput: .systemOrange
                case .idle: .lightGray
                case .error: .systemRed
                }
                let cell = digitWidth * CGFloat(text.length)
                let size = text.size(withAttributes: [.font: font])
                text.draw(at: NSPoint(x: x + (cell - size.width) / 2, y: 10.5 - size.height / 2),
                          withAttributes: [.font: font, .foregroundColor: color])
                x += cell + gap
            }
            return true
        }
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if wantsMenu, let menu = menuProvider?() {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            onPrimaryClick?()
        }
    }
}
