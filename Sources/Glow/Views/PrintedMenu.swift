import AppKit
import SwiftUI

/// One line of a menu that exists in both designs (native, or printed in Risograph).
enum MenuEntry {
    case button(String, enabled: Bool = true, action: @MainActor () -> Void)
    /// One of a set of options, with its picture and a check mark on the current one.
    case choice(String, symbol: String, checked: Bool, action: @MainActor () -> Void)
    case note(String)
    case separator
    /// Stays open when clicked (the color picker).
    case content(AnyView)

    /// What clicking the entry does, if it can be clicked.
    var action: (@MainActor () -> Void)? {
        switch self {
        case .button(_, true, let action), .choice(_, _, _, let action): action
        default: nil
        }
    }
}

/// The Risograph menu. A native NSMenu always keeps the system's own frame, so this is a small panel
/// that behaves like one: click outside or Esc closes it, ↑/↓ and Return pick an item. It never becomes
/// the key window, because the menu bar popover closes as soon as it loses that.
@MainActor
final class PrintedMenu {
    private(set) static var current: PrintedMenu?

    let state: PrintedMenuState
    let panel: NSPanel
    private weak var parent: NSWindow?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []

    /// `point` (screen coordinates) becomes the menu's top-left corner, moved as needed to stay on the screen.
    @discardableResult
    static func show(_ entries: [MenuEntry], at point: NSPoint, from parent: NSWindow) -> PrintedMenu {
        current?.close()
        let menu = PrintedMenu(entries, at: point, from: parent)
        current = menu
        return menu
    }

    private init(_ entries: [MenuEntry], at point: NSPoint, from parent: NSWindow) {
        state = PrintedMenuState(entries: entries)
        self.parent = parent
        let host = FirstClickHostingView(rootView: PrintedMenuView(state: state))
        let size = host.fittingSize
        var origin = NSPoint(x: point.x, y: point.y - size.height)
        if let area = (parent.screen ?? NSScreen.main)?.visibleFrame {
            origin.x = max(area.minX + 4, min(origin.x, area.maxX - size.width - 4))
            origin.y = max(area.minY + 4, min(origin.y, area.maxY - size.height))
        }
        panel = NeverKeyPanel(contentRect: NSRect(origin: origin, size: size),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.appearance = NSAppearance(named: .aqua)
        panel.contentView = host
        panel.level = parent.level
        panel.setAccessibilityRole(.menu)
        state.close = { [weak self] in self?.close() }

        parent.addChildWindow(panel, ordered: .above)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) == true } ? nil : event
        }
        let gone: [(Notification.Name, Any?)] = [
            (NSWindow.didResignKeyNotification, parent), (NSWindow.willCloseNotification, parent),
            (NSApplication.didResignActiveNotification, nil),
        ]
        observers = gone.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }

    /// True if the event was for the menu and must not reach the window below.
    func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            if event.window === panel { return false }
            let swallow = event.type == .leftMouseDown && event.window === parent
            close()                     // a right-click goes on, so it can open the next menu
            return swallow
        case .keyDown:
            if event.modifierFlags.contains(.command) { close(); return false }
            switch event.keyCode {
            case 53: close()
            case 125: state.move(1)
            case 126: state.move(-1)
            case 36, 49, 76: state.runHighlighted()
            default: break
            }
            return true
        default: return false
        }
    }

    private final class NeverKeyPanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// The panel is never key, so the first click has to count.
    private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

@MainActor
@Observable
final class PrintedMenuState {
    let entries: [MenuEntry]
    var highlighted: Int?
    @ObservationIgnored var close: () -> Void = {}

    init(entries: [MenuEntry]) { self.entries = entries }

    private var selectable: [Int] {
        entries.indices.filter { entries[$0].action != nil }
    }

    func move(_ step: Int) {
        let rows = selectable
        guard !rows.isEmpty else { return }
        guard let highlighted, let i = rows.firstIndex(of: highlighted) else {
            self.highlighted = step > 0 ? rows.first : rows.last
            return
        }
        self.highlighted = rows[(i + step + rows.count) % rows.count]
    }

    func runHighlighted() { if let highlighted { run(highlighted) } }

    func run(_ index: Int) {
        guard let action = entries[index].action else { return }
        close()
        action()
    }
}

@MainActor
struct PrintedMenuView: View {
    let state: PrintedMenuState

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Riso.radius)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(state.entries.indices, id: \.self) { row($0) }
        }
        .padding(.vertical, 6)
        .fixedSize()
        .foregroundStyle(Riso.blue)
        .background { ZStack { Riso.paper; Riso.Grain(strength: 0.7) }.clipShape(shape) }
        .overlay(shape.strokeBorder(Riso.blue, lineWidth: 2))
        .background(shape.fill(Riso.pink).offset(x: 4, y: 3))
        .padding(.trailing, 4)
        .padding(.bottom, 3)
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder
    private func row(_ index: Int) -> some View {
        switch state.entries[index] {
        case .button(let title, let enabled, _):
            let lit = state.highlighted == index
            Button { state.run(index) } label: {
                Text(title)
                .font(Riso.bold(13))
                .foregroundStyle(lit ? Riso.paper : Riso.blue)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
                .background(lit ? Riso.blue : .clear)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
            .onHoverAlways { inside in
                if inside, enabled { state.highlighted = index }
                else if state.highlighted == index { state.highlighted = nil }
            }
        case .choice(let title, let symbol, let checked, _):
            let lit = state.highlighted == index
            Button { state.run(index) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(checked ? 1 : 0)
                    Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 18)
                    Text(title).font(Riso.bold(13))
                }
                .foregroundStyle(lit ? Riso.paper : Riso.blue)
                .padding(.leading, 10)
                .padding(.trailing, 16)
                .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
                .background(lit ? Riso.blue : .clear)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(checked ? .isSelected : [])
            .onHoverAlways { inside in
                if inside { state.highlighted = index }
                else if state.highlighted == index { state.highlighted = nil }
            }
        case .note(let text):
            Text(text).font(Riso.medium(12)).padding(.horizontal, 14).padding(.vertical, 5)
        case .separator:
            Riso.DashedRule().padding(.horizontal, 12).padding(.vertical, 6)
        case .content(let view):
            view
        }
    }
}

extension View {
    /// `onHover` that also works in a window that isn't key.
    func onHoverAlways(_ action: @escaping (Bool) -> Void) -> some View {
        overlay(HoverArea(action: action).accessibilityHidden(true))
    }
}

private struct HoverArea: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> AreaView { AreaView() }
    func updateNSView(_ view: AreaView, context: Context) { view.action = action }

    final class AreaView: NSView {
        var action: (Bool) -> Void = { _ in }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { action(true) }
        override func mouseExited(with event: NSEvent) { action(false) }
    }
}
