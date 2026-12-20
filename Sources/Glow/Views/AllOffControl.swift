import AppKit
import SwiftUI

/// One button: "All off in 5 min" starts the timer, and while it counts down, a click stops it.
/// The minutes are set in Settings ("Right away" switches off without a countdown).
@MainActor
struct AllOffControl: View {
    @Environment(AppModel.self) private var model

    private var isRiso: Bool { model.design == .risograph }
    private var isRunning: Bool { model.timerFireDate != nil || model.timerIsStarting }

    var body: some View {
        Button { model.toggleAllOff() } label: { label }
            .buttonStyle(AllOffButtonStyle(riso: isRiso, running: isRunning))
            .fixedSize()
            .help(isRunning ? "Stop the timer" : model.allOffMinutes == 0
                ? "Turn all lamps off" : "Turn all lamps off in \(AllOffDelay.settingTitle(model.allOffMinutes))")
            .accessibilityHint(isRunning ? "Stops the timer" : "")
            .animation(.easeOut(duration: 0.15), value: isRunning)
    }

    @ViewBuilder
    private var label: some View {
        if isRunning {
            HStack(spacing: 7) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 8, weight: .bold))
                    .accessibilityHidden(true)
                if let fireDate = model.timerFireDate {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        text("Off in \(Self.format(fireDate.timeIntervalSince(context.date)))")
                    }
                } else {
                    text("Starting…")
                }
            }
            .foregroundStyle(isRiso ? Riso.blue : Self.countdownText)
        } else {
            text(AllOffDelay.buttonTitle(model.allOffMinutes))
        }
    }

    private func text(_ string: String) -> some View {
        Text(isRiso ? string.uppercased() : string)
            .font(isRiso ? Riso.bold(12) : .system(size: 12, weight: .semibold).monospacedDigit())
            .tracking(isRiso ? 0.5 : 0)
    }

    /// System orange is too faint on a light background; use a deeper orange there (WCAG AA).
    static let countdownText = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .systemOrange : NSColor(srgbRed: 0.62, green: 0.30, blue: 0.0, alpha: 1)
    })

    static func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

private struct AllOffButtonStyle: ButtonStyle {
    let riso: Bool
    let running: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        if riso {
            // Blue block with a pink plate behind it; pressing closes the gap. Running: outline only.
            let shape = RoundedRectangle(cornerRadius: 2)
            configuration.label
                .foregroundStyle(Riso.paper)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(shape.fill(running ? Riso.paper : Riso.blue))
                .overlay(shape.strokeBorder(Riso.blue, lineWidth: 2))
                .background(shape.fill(Riso.pink.opacity(0.8)).offset(x: pressed ? 0 : 3, y: pressed ? 0 : 2))
                .contentShape(Rectangle())
        } else {
            configuration.label
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(running
                    ? PillShape(fill: .orange.opacity(pressed ? 0.28 : 0.16), stroke: .orange.opacity(0.45))
                    : PillShape(fill: .primary.opacity(pressed ? 0.18 : 0.10), stroke: .primary.opacity(0.10)))
                .contentShape(Capsule())
        }
    }
}

/// Capsule background with a hairline border, drawn as one layer.
private struct PillShape: View {
    let fill: Color
    let stroke: Color
    var body: some View {
        // A capsule's outline drew small straight stubs at both ends; a rounded rectangle with
        // half the height as radius looks the same without them.
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)
        return shape.fill(fill).overlay(shape.strokeBorder(stroke, lineWidth: 1))
    }
}
