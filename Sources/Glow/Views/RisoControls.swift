import AppKit
import SwiftUI

// Risograph versions of the controls in the Settings window (and the small popover pages).

/// Blue block with a pink plate behind it; pressing closes the gap.
struct RisoButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        let pressed = configuration.isPressed
        configuration.label
            .font(Riso.bold(12))
            .foregroundStyle(Riso.paper)
            .padding(.horizontal, 12)
            .frame(minHeight: 25)
            .background(shape.fill(Riso.blue))
            .background(shape.fill(Riso.pink.opacity(0.8)).offset(x: pressed ? 0 : 3, y: pressed ? 0 : 2))
            .contentShape(Rectangle())
            .compositingGroup()
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// A settings row: label on the left, printed switch on the right.
struct RisoToggleRowStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Toggle("", isOn: configuration.$isOn).toggleStyle(RoomSwitchStyle(riso: true)).labelsHidden()
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct RisoLabeledStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline) {
            configuration.label
            Spacer(minLength: 12)
            configuration.content.font(Riso.bold(13)).multilineTextAlignment(.trailing)
        }
    }
}

/// Boxed choices next to each other; the chosen one is inked blue.
struct RisoChoice<Value: Hashable>: View {
    struct Option { let value: Value; let title: String; var spoken: String? = nil }
    let label: String
    let options: [Option]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(Riso.bold(12))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(selected ? Riso.paper : Riso.blue)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 25)
                        .background(selected ? Riso.blue : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label): \(option.spoken ?? option.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                if index < options.count - 1 { Riso.blue.frame(width: 2) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Riso.blue, lineWidth: 2))
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .background(RoundedRectangle(cornerRadius: 2).fill(Riso.paper))
        .background(RoundedRectangle(cornerRadius: 2).fill(Riso.pink.opacity(0.8)).offset(x: 3, y: 2))
    }
}

/// A titled group: a native form section, or a printed heading over a blue-edged box.
struct SettingsSection<Content: View>: View {
    let title: String
    let riso: Bool
    @ViewBuilder var content: Content

    var body: some View {
        if riso {
            VStack(alignment: .leading, spacing: 7) {
                Text(title.uppercased())
                    .font(Riso.bold(11))
                    .tracking(2)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 12) { content }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: Riso.radius).strokeBorder(Riso.blue, lineWidth: 2))
            }
        } else {
            Section(title) { content }
        }
    }
}

/// A scroll view with a printed scrollbar that's always there while the content doesn't fit.
/// (With a mouse, macOS draws its own on a white strip, so that one stays off.)
struct RisoScroll<Content: View>: View {
    var handle = ScrollHandle()
    @ViewBuilder var content: Content
    @State private var frame = CGRect.zero          // the content, seen from the viewport

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical) {
                content
                    .background(ScrollHandleView(handle: handle))
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: ContentFrameKey.self, value: geo.frame(in: .named("risoScroll")))
                    })
            }
            .scrollIndicators(.never)
            .coordinateSpace(name: "risoScroll")
            .onPreferenceChange(ContentFrameKey.self) { frame = $0 }
            .overlay(alignment: .trailing) {
                let bar = RisoScrollBar(visible: viewport.size.height, total: frame.height, offset: -frame.minY,
                                        track: viewport.size.height - 16)
                if bar.isNeeded {
                    RisoScrollBarView(bar: bar) { handle.scroll(to: $0) }
                        .padding(.vertical, 8)
                        .padding(.trailing, 3)
                }
            }
        }
    }
}

/// The scrollbar's arithmetic: where the thumb sits, and which offset a dragged thumb means.
struct RisoScrollBar {
    let visible, total, offset, track: CGFloat

    var isNeeded: Bool { total > visible + 1 && track > 0 }
    var thumb: CGFloat { min(track, max(28, track * visible / total)) }
    private var range: CGFloat { total - visible }
    var thumbTop: CGFloat { min(1, max(0, offset / range)) * (track - thumb) }
    func offset(forThumbTop top: CGFloat) -> CGFloat {
        guard track > thumb else { return 0 }
        return min(1, max(0, top / (track - thumb))) * range
    }
}

private struct RisoScrollBarView: View {
    let bar: RisoScrollBar
    let onScroll: (CGFloat) -> Void
    /// Where on the thumb it was grabbed.
    @State private var grab: CGFloat?

    var body: some View {
        ZStack(alignment: .top) {
            Riso.blue.frame(width: 2).frame(maxHeight: .infinity)
            RoundedRectangle(cornerRadius: 2)
                .fill(grab == nil ? Riso.blue : Riso.pink)
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Riso.blue, lineWidth: 2))
                .frame(width: 8, height: bar.thumb)
                .offset(y: bar.thumbTop)
        }
        .frame(width: 10, height: bar.track)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let y = value.startLocation.y
                // Grabbing the thumb drags it; a click on the line brings the thumb there.
                let onThumb = y >= bar.thumbTop && y <= bar.thumbTop + bar.thumb
                let held = grab ?? (onThumb ? y - bar.thumbTop : bar.thumb / 2)
                if grab == nil { grab = held }
                onScroll(bar.offset(forThumbTop: value.location.y - held))
            }
            .onEnded { _ in grab = nil })
        .accessibilityHidden(true)               // VoiceOver scrolls the list itself
    }
}

/// Scrolls the AppKit scroll view behind a SwiftUI one (SwiftUI has no "scroll to this offset" on macOS 14).
@MainActor
final class ScrollHandle {
    fileprivate(set) weak var view: NSView?
    var scrollView: NSScrollView? { view?.enclosingScrollView }

    func scroll(to offset: CGFloat) {
        guard let scrollView else { return }
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: offset))
        scrollView.reflectScrolledClipView(clip)
    }
}

private struct ScrollHandleView: NSViewRepresentable {
    let handle: ScrollHandle
    func makeNSView(context: Context) -> NSView { let view = NSView(); handle.view = view; return view }
    func updateNSView(_ view: NSView, context: Context) { handle.view = view }
}

private struct ContentFrameKey: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { if value == .zero { value = nextValue() } }
}

/// Scrolls with the printed scrollbar in Risograph, with the system's scrollbar otherwise.
struct SettingsScroll<Content: View>: View {
    let riso: Bool
    @ViewBuilder var content: Content
    var body: some View {
        if riso { RisoScroll { content } } else { ScrollView(.vertical, showsIndicators: true) { content } }
    }
}

/// Keeps the Settings window above other windows until it's closed, so it doesn't get lost behind them
/// (Glow has no Dock icon to bring it back with). In Risograph it also puts paper behind the title bar, and
/// keeps its title and buttons in their light look, whatever the theme is. A view of its own, slid in under the bar: after changing the window's
/// background color and back, AppKit draws the standard background over the close button.
struct SettingsWindowStyler: NSViewRepresentable {
    let riso: Bool

    func makeNSView(context: Context) -> StylerView { StylerView() }
    func updateNSView(_ view: StylerView, context: Context) { view.riso = riso }

    final class StylerView: NSView {
        var riso = false { didSet { if riso != oldValue { apply() } } }
        private let paper = PaperView()

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow()
            if let window, window.styleMask.contains(.titled) {
                window.level = .floating
                window.hidesOnDeactivate = false
            }
            apply()
        }

        private func apply() {
            guard let window, window.styleMask.contains(.titled) else { paper.removeFromSuperview(); return }
            window.appearance = riso ? NSAppearance(named: .aqua) : nil      // nil: follow the theme again
            guard riso, let bar = titleBar(of: window), let frame = bar.superview else { paper.removeFromSuperview(); return }
            paper.frame = bar.frame
            paper.autoresizingMask = [.width, .minYMargin]
            frame.addSubview(paper, positioned: .below, relativeTo: bar)
        }

        /// The window's own subview that holds the close button.
        private func titleBar(of window: NSWindow) -> NSView? {
            var view: NSView? = window.standardWindowButton(.closeButton)
            while let current = view, current.superview !== window.contentView?.superview { view = current.superview }
            return view
        }
    }

    private final class PaperView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            Riso.paperPattern.setFill()
            bounds.fill()               // not dirtyRect: that can reach past this view
        }
    }
}
