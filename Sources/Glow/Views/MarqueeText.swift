import AppKit
import SwiftUI

/// One line of text that slides sideways when it doesn't fit, instead of ending in "…".
/// Text that fits is plain text and costs nothing. With Reduce Motion on, it's cut with "…" as before.
struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleWidth: CGFloat = 0
    @State private var fullWidth: CGFloat = 0
    @State private var start: Date?              // nil while the window is hidden: nothing runs
    #if DEBUG
    /// Snapshots: a fixed moment of the slide, in seconds.
    nonisolated(unsafe) static var previewTime: Double?
    #endif

    private var slides: Bool { Marquee.overflows(text: fullWidth, visible: visibleWidth) && !reduceMotion }

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(slides ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { visibleWidth = $0 }
            .background(alignment: .leading) {
                Text(text).font(font).lineLimit(1).fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fullWidth = $0 }
            }
            .overlay(alignment: .leading) { if slides { sliding } }
            .allowsHitTesting(false)
            .background(WindowVisibility { visible in
                if !visible { start = nil } else if start == nil { start = .now }
            })
            .onChange(of: text) { if start != nil { start = .now } }
    }

    private var sliding: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: start == nil)) { context in
            let offset = Marquee.offset(at: elapsed(context.date), text: fullWidth)
            // The second copy follows the first, so the loop has no jump.
            HStack(spacing: Marquee.gap) {
                Text(text).fixedSize()
                Text(text).fixedSize()
            }
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .offset(x: -offset)
            .frame(width: visibleWidth, alignment: .leading)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(offset > 0 ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Marquee.fade)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Marquee.fade)
                }
            }
        }
    }

    private func elapsed(_ now: Date) -> Double {
        #if DEBUG
        if let time = Self.previewTime { return time }
        #endif
        return start.map { now.timeIntervalSince($0) } ?? 0
    }
}

/// The slide's timing: rest at the start so the name can be read, slide one full length, repeat.
enum Marquee {
    static let gap: CGFloat = 28
    static let fade: CGFloat = 8
    static let speed: CGFloat = 26               // points per second
    static let rest: Double = 2

    static func overflows(text: CGFloat, visible: CGFloat) -> Bool { visible > 0 && text > visible + 0.5 }

    static func offset(at time: Double, text: CGFloat) -> CGFloat {
        let distance = text + gap
        let lap = rest + Double(distance / speed)
        let t = max(0, time).truncatingRemainder(dividingBy: lap)
        return t <= rest ? 0 : min(distance, CGFloat(t - rest) * speed)
    }
}

/// Reports whether the window around a view is on screen. A closed popover keeps its views alive
/// (and their animations running), so `onDisappear` alone isn't enough.
private struct WindowVisibility: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> ProbeView { let view = ProbeView(); view.onChange = onChange; return view }
    func updateNSView(_ view: ProbeView, context: Context) { view.onChange = onChange }

    final class ProbeView: NSView {
        var onChange: (@MainActor (Bool) -> Void)?
        private var last: Bool?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(report),
                                                       name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            DispatchQueue.main.async { [weak self] in self?.report() }      // not during a view update
        }

        @objc private func report() {
            let visible = window?.occlusionState.contains(.visible) == true && window?.isVisible == true
            guard visible != last else { return }
            last = visible
            onChange?(visible)
        }
    }
}
