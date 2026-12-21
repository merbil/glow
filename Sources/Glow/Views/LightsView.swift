import AppKit
import SwiftUI

@MainActor
struct LightsView: View {
    @Environment(AppModel.self) private var model
    @State private var contentHeight: CGFloat = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Metrics.gridSpacing), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            if model.hasUnseenUpdate { UpdateBanner() }

            header
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 12)

            ScrollView(.vertical, showsIndicators: false) {
                rooms
                    .padding(.horizontal, 14)
                    // Without a bridge connection clicks can't do anything: show that.
                    .disabled(isOffline)
                    .opacity(isOffline ? 0.55 : 1)
                    .animation(.easeOut(duration: 0.25), value: isOffline)
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: HeightKey.self, value: geo.size.height)
                    })
            }
            .frame(height: min(max(contentHeight, 1), Metrics.maxListHeight))
            .onPreferenceChange(HeightKey.self) { contentHeight = $0 }

            if isRiso {
                Riso.DashedRule().padding(.horizontal, 18)
            } else {
                Divider().padding(.horizontal, 14)
            }
            FooterView()
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                if isRiso {
                    Riso.Title(text: "Lights")
                } else {
                    Text("Lights")
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(summary)
                    .font(isRiso ? Riso.medium(12) : .system(size: 11.5))
                    .foregroundStyle(isRiso ? AnyShapeStyle(Riso.blue) : AnyShapeStyle(.secondary))
                    .contentTransition(.numericText())
            }
            Spacer()
            AllOffControl()
                .disabled(isOffline)
                .compositingGroup()          // fade the button as one piece, not layer by layer
                .opacity(isOffline ? 0.5 : 1)
        }
    }

    private var isRiso: Bool { model.design == .risograph }

    private var isOffline: Bool {
        if case .offline = model.connection { return true }
        return false
    }

    private var summary: String {
        let total = model.visibleLampCount
        if total == 0 { return "No lamps shown" }
        let on = model.onCount
        return on == 0 ? "All \(total) off" : "\(on) of \(total) on"
    }

    @ViewBuilder
    private var rooms: some View {
        if model.sections.isEmpty {
            EmptyStateView()
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(model.sections) { section in
                    VStack(alignment: .leading, spacing: 7) {
                        RoomHeader(section: section)
                        LazyVGrid(columns: columns, spacing: Metrics.gridSpacing) {
                            ForEach(section.lamps) { lamp in
                                LampTile(
                                    lamp: lamp,
                                    name: model.displayName(lamp),
                                    model: model,
                                    design: model.design,
                                    icon: model.icon(for: lamp),
                                    onToggle: { model.toggle(lamp) },
                                    onBrightness: { model.setBrightness(lamp, to: $0) },
                                    onColor: { model.setColor(lamp, $0) },
                                    onWhite: { model.setWhite(lamp, $0) },
                                    onRename: { model.page = .rename(lamp.id) },
                                    onHide: { withAnimation { model.setLampHidden(lamp, true) } }
                                )
                            }
                        }
                    }
                    // The empty space of a room too, out to the window's edges; tiles have their own menu on top.
                    .background(RoomMenu.catcher(section, model: model).padding(.horizontal, -14).padding(.vertical, -7))
                }
            }
            .padding(.bottom, 10)
        }
    }
}

/// Room title with an on/off switch for the whole room.
@MainActor
private struct RoomHeader: View {
    @Environment(AppModel.self) private var model
    let section: LampSection

    private var reachable: Bool { section.anyReachable }
    private var isRiso: Bool { model.design == .risograph }

    var body: some View {
        HStack(spacing: 6) {
            Text(section.title.uppercased())
                .font(isRiso ? Riso.bold(11) : .system(size: 11, weight: .semibold))
                .tracking(isRiso ? 2 : 0.6)
                .foregroundStyle(isRiso ? AnyShapeStyle(Riso.blue) : AnyShapeStyle(.secondary))
                .lineLimit(1)
            Spacer(minLength: 8)
            if let timer = model.roomTimers[section.id] { countdown(timer) }
            Toggle("", isOn: Binding(
                get: { section.anyOn },
                set: { model.setRoom(section, on: $0) }
            ))
            .toggleStyle(RoomSwitchStyle(riso: isRiso))
            .controlSize(.mini)
            .labelsHidden()
            .disabled(!reachable)
            .accessibilityLabel("\(section.title): all lamps")
            .help(section.anyOn ? "Turn off everything in \(section.title)" : "Turn on everything in \(section.title)")
        }
        .padding(.leading, 4)
        .padding(.trailing, 2)
        .contentShape(Rectangle())
        .overlay(RoomMenu.catcher(section, model: model))
        .accessibilityAction(named: RoomMenu.timerTitle(section, model: model)) { model.toggleRoomTimer(section) }
        .accessibilityAction(named: "Hide \(section.title) from Glow") { model.setRoomHidden(section.id, true) }
    }

    /// Only there while the room's timer runs.
    private func countdown(_ timer: AppModel.RoomTimer) -> some View {
        Group {
            if let fireDate = timer.fireDate {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Off in \(AllOffControl.format(fireDate.timeIntervalSince(context.date)))")
                }
            } else {
                Text("Starting…")
            }
        }
        .font(isRiso ? Riso.bold(11) : .system(size: 11, weight: .semibold).monospacedDigit())
        .foregroundStyle(isRiso ? Riso.blue : AllOffControl.countdownText)
        .padding(.trailing, 2)
    }
}

/// The room's right-click menu, native or printed.
@MainActor
enum RoomMenu {
    static func entries(_ section: LampSection, model: AppModel) -> [MenuEntry] {
        [
            .button(timerTitle(section, model: model), enabled: model.roomTimers[section.id] != nil || section.anyOn,
                    action: { model.toggleRoomTimer(section) }),
            .separator,
            .button("Hide \(section.title) from Glow", action: { withAnimation { model.setRoomHidden(section.id, true) } }),
            .button("Lamps & Rooms…", action: { model.openSettings(.arrange) }),
        ]
    }

    static func timerTitle(_ section: LampSection, model: AppModel) -> String {
        model.roomTimers[section.id] != nil
            ? "Stop the timer for \(section.title)"
            : "Turn off \(section.title) in \(AllOffDelay.short(model.roomTimerMinutes))"
    }

    static func catcher(_ section: LampSection, model: AppModel) -> some View {
        RightClickCatcher(name: "room " + section.id) { event, view in
            guard let window = view.window else { return }
            let entries = entries(section, model: model)
            if model.design == .risograph {
                PrintedMenu.show(entries, at: window.convertPoint(toScreen: event.locationInWindow), from: window)
            } else {
                NSMenu.popUpContextMenu(NSMenu(entries), with: event, for: view)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Shown once after an update.
@MainActor
private struct UpdateBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(.yellow)
            Text("Glow was updated to \(AppInfo.version).")
                .font(.system(size: 12))
            Button("What's new") {
                model.markUpdateSeen()
                model.openSettings(.about)
            }
            .buttonStyle(.link)
            .font(.system(size: 12, weight: .medium))
            Spacer()
            Button {
                withAnimation { model.markUpdateSeen() }
            } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.yellow.opacity(0.12)))
        .padding(.horizontal, 14)
        .padding(.top, 12)
    }
}

@MainActor
private struct EmptyStateView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "lightbulb.slash")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
            Text(model.connection == .live ? "No lamps to show" : "Connecting to your Hue Bridge…")
                .font(.system(size: 12.5, weight: .medium))
            if model.hiddenCount > 0 {
                Button("Show hidden lamps and rooms") { model.unhideAll() }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
