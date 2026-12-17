import SwiftUI
import NovaCore

extension Color {
    static let iris = Color(red: 0.32, green: 0.31, blue: 0.86)
    static let tealInk = Color(red: 0.02, green: 0.55, blue: 0.48)
    static let panel = Color(nsColor: .controlBackgroundColor)
    static let ink = Color(nsColor: .labelColor)
    static let muted = Color(nsColor: .secondaryLabelColor)
}

struct Wave: View {
    var active = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        TimelineView(.animation(minimumInterval: 1/24, paused: !active || reduce)) { timeline in
            Canvas { context, size in
                let heights = [0.18, 0.40, 0.72, 0.55, 0.92, 0.68, 0.40, 0.56, 0.21]
                let offsets = [0.04, 0.03, 0.0, 0.10, -0.03, 0.06, -0.04, -0.09, 0.0]
                let w = size.width / 12.4
                for i in heights.indices {
                    let phase = timeline.date.timeIntervalSinceReferenceDate * 5 + Double(i) * 1.6
                    let factor = (active && !reduce) ? 0.79 + 0.22 * sin(phase) : 1
                    let h = max(w, size.height * heights[i] * factor)
                    let rect = CGRect(x: (size.width - w) * Double(i) / 8, y: (size.height - h) / 2 + size.height * offsets[i],
                                      width: w, height: h)
                    context.fill(Path(roundedRect: rect, cornerRadius: w / 2),
                                 with: .linearGradient(Gradient(colors: [Color(red: 0.04, green: 0.74, blue: 0.64),
                                                                        Color(red: 0.22, green: 0.49, blue: 0.97),
                                                                        Color(red: 0.54, green: 0.28, blue: 0.96)]),
                                                       startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height * 0.65)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct SmallControl: View {
    let icon: String
    let title: String
    var active = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(active ? Color.iris : .primary.opacity(0.78))
                .frame(width: 30, height: 30)
                .background(.primary.opacity(hover || active ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(title).accessibilityLabel(title)
    }
}

struct OwnAnchor: NSViewRepresentable {
    final class Anchor: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    let name: String
    let agent: Agent
    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        agent.desktop.controls[name] = { [weak view] in
            guard let view, let window = view.window, window.isVisible, !window.isMiniaturized else { return nil }
            return window.convertToScreen(view.convert(view.bounds, to: nil))
        }
        return view
    }
    func updateNSView(_ nsView: Anchor, context: Context) {}
}
