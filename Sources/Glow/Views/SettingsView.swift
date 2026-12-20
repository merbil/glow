import SwiftUI

/// The Glow Settings window (the gear in the popover, or ⌘,).
@MainActor
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            // Icon tabs like the system's own Settings windows (a plain TabView draws a
            // segmented control half-overlapping the content box, which looked off).
            HStack(spacing: 4) {
                tabButton(.general, "General", "gearshape", key: "1")
                tabButton(.arrange, "Lamps & Rooms", "square.grid.2x2", key: "2")
                tabButton(.about, "About", "info.circle", key: "3")
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) { quitButton.padding(.trailing, 10) }
            .padding(.vertical, 8)
            if isRiso { Riso.DashedRule().padding(.horizontal, 18) } else { Divider() }
            Group {
                switch model.settingsTab {
                case .general: GeneralTab()
                case .arrange: ArrangeView()
                case .about: AboutTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .modifier(DesignBackdrop(design: model.design, fillsWindow: false))
        .frame(width: 480, height: 640)
        // SwiftUI draws the title bar's grey itself; without it the window's paper shows.
        .toolbarBackground(isRiso ? .hidden : .automatic, for: .windowToolbar)
        .background(SettingsWindowStyler(riso: isRiso))
    }

    private var isRiso: Bool { model.design == .risograph }

    /// Quits right away. Set apart from the tabs: a red power sign, or a pink block in Risograph.
    private var quitButton: some View {
        Button { NSApplication.shared.terminate(nil) } label: {
            VStack(spacing: 3) {
                Image(systemName: "power")
                    .font(.system(size: 16, weight: .medium))
                    .frame(height: 22)
                    .accessibilityHidden(true)
                Text("Quit")
                    .font(isRiso ? Riso.bold(11) : .system(size: 11))
            }
            .foregroundStyle(isRiso ? Riso.paper : Color(nsColor: .systemRed))
            .frame(minWidth: 40)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background {
                if isRiso {
                    RoundedRectangle(cornerRadius: 2).fill(Riso.blue).offset(x: 3, y: 2)
                    RoundedRectangle(cornerRadius: 2).fill(Riso.pink)
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.red.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.red.opacity(0.35)))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Quit Glow. Timers that are running still go off on the bridge.")
        .accessibilityLabel("Quit Glow")
    }

    private func tabButton(_ tab: SettingsTab, _ title: String, _ icon: String, key: KeyEquivalent) -> some View {
        let selected = model.settingsTab == tab
        return Button { model.settingsTab = tab } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .frame(height: 22)
                    .accessibilityHidden(true)
                Text(title)
                    .font(isRiso ? Riso.bold(11) : .system(size: 11))
            }
            .foregroundStyle(isRiso ? (selected ? Riso.paper : Riso.blue) : selected ? Color.accentColor : Color.secondary)
            .frame(minWidth: 74)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background {
                if isRiso {
                    if selected {
                        RoundedRectangle(cornerRadius: 2).fill(Riso.pink.opacity(0.8)).offset(x: 3, y: 2)
                        RoundedRectangle(cornerRadius: 2).fill(Riso.blue)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(selected ? 0.08 : 0))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: .command)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Lets the menu-bar code open the Settings window (SwiftUI's openWindow lives in the view tree).
@MainActor
struct SettingsOpener: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear.onAppear {
            model.openSettingsWindow = { openWindow(id: "settings") }
        }
    }
}

// MARK: - General

@MainActor
private struct GeneralTab: View {
    @Environment(AppModel.self) private var model
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var confirmForget = false
    private var updater: Updater { Updater.shared }

    private var latestText: String {
        // A release found earlier stays visible while a check runs or fails.
        if let release = updater.available, updater.state != .checking { return release.version }
        switch updater.state {
        case .idle: return "Not checked yet"
        case .checking: return "Checking…"
        case .upToDate: return "You're up to date"
        case .failed: return "Couldn't check"
        case .available(let release): return release.version
        case .downloading, .verifying, .installing, .installFailed, .needsManualDownload:
            return updater.available?.version ?? "Couldn't check"
        }
    }

    private var isRiso: Bool { model.design == .risograph }

    var body: some View {
        Group {
            if isRiso {
                RisoScroll {
                    VStack(alignment: .leading, spacing: 18) { sections }
                        .font(Riso.medium(13))
                        .toggleStyle(RisoToggleRowStyle())
                        .labeledContentStyle(RisoLabeledStyle())
                        .padding(20)
                }
            } else {
                Form { sections }.formStyle(.grouped)
            }
        }
        .alert("Forget this Hue Bridge?", isPresented: $confirmForget) {
            Button("Cancel", role: .cancel) {}
            Button("Forget Bridge", role: .destructive) { model.forgetBridge() }
        } message: {
            Text("Glow will disconnect and remove its key. To use Glow again you'll pair by pressing the bridge button. Your lamps and Hue app are not changed.")
        }
    }

    private var theme: Binding<AppearanceSetting> { Binding(get: { model.appearance }, set: { model.setAppearance($0) }) }
    private var design: Binding<DesignSetting> { Binding(get: { model.design }, set: { model.setDesign($0) }) }
    private var allOffMinutes: Binding<Int> { Binding(get: { model.allOffMinutes }, set: { model.setAllOffMinutes($0) }) }

    @ViewBuilder
    private var sections: some View {
        SettingsSection(title: "Appearance", riso: isRiso) {
            if isRiso {
                risoRow("Theme") {
                    RisoChoice(label: "Theme", options: AppearanceSetting.allCases.map { .init(value: $0, title: $0.title) }, selection: theme)
                            .compositingGroup()
                            .opacity(0.4)
                            .disabled(true)
                }
                risoRow("Design") {
                    RisoChoice(label: "Design", options: DesignSetting.allCases.map { .init(value: $0, title: $0.title) }, selection: design)
                }
            } else {
                Picker("Theme", selection: theme) {
                    ForEach(AppearanceSetting.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Design", selection: design) {
                    ForEach(DesignSetting.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if isRiso {
                Text("Risograph is always on light paper, so the theme is only for Boring.")
                    .font(Riso.medium(11.5))
                    .foregroundStyle(model.design.secondary)
            }
        }
        SettingsSection(title: "All off button", riso: isRiso) {
            if isRiso {
                Text("Turn the lamps off after")
                RisoChoice(label: "Turn the lamps off after", options: AllOffDelay.options.map {
                    .init(value: $0, title: $0 == 0 ? "Right away" : $0 == 60 ? "60 min" : "\($0)", spoken: AllOffDelay.settingTitle($0))
                }, selection: allOffMinutes)
                roomNote.font(Riso.medium(11.5))
            } else {
                Picker("Turn the lamps off after", selection: allOffMinutes) {
                    ForEach(AllOffDelay.options, id: \.self) { Text(AllOffDelay.settingTitle($0)).tag($0) }
                }
                roomNote.font(.caption)
            }
        }
        SettingsSection(title: "Startup", riso: isRiso) {
            Toggle("Open Glow when you log in", isOn: Binding(
                get: { launchAtLogin },
                set: { LaunchAtLogin.set($0); launchAtLogin = LaunchAtLogin.isEnabled }
            ))
        }
        SettingsSection(title: "Updates", riso: isRiso) {
            Toggle("Check for updates automatically", isOn: Binding(
                get: { updater.automaticChecks }, set: { updater.automaticChecks = $0 }
            ))
            LabeledContent("Installed version", value: updater.currentVersion)
            LabeledContent("Latest version", value: latestText)
            HStack {
                if let progress = updater.state.progressText {
                    ProgressView().controlSize(.small)
                    Text(progress).font(.caption).foregroundStyle(model.design.secondary)
                } else if updater.available != nil, !updater.offersInstall {
                    VStack(alignment: .leading, spacing: 4) {
                        if let notice = updater.notice { Text(notice) }
                        Text("Open the downloaded file and drag Glow to Applications, replacing the old one.")
                    }
                    .font(.caption)
                    .foregroundStyle(model.design.secondary)
                }
                Spacer()
                if let release = updater.available {
                    if updater.offersInstall {
                        Button("Update to Glow \(release.version)") { Task { await updater.install() } }
                            .modifier(ProminentButton(riso: isRiso))
                            .disabled(updater.isWorking)
                    } else {
                        Button("Download Glow \(release.version)") { updater.download() }
                            .modifier(ProminentButton(riso: isRiso))
                    }
                } else {
                    Button("Check Now") { Task { await updater.check() } }
                        .disabled(!updater.isRunning || updater.state == .checking)
                }
            }
        }
        SettingsSection(title: "Hue Bridge", riso: isRiso) {
            LabeledContent("Status", value: statusText)
            if let host = model.bridgeHost {
                LabeledContent("Address", value: host)
            }
            HStack {
                Spacer()
                Button("Forget Hue Bridge…", role: .destructive) { confirmForget = true }
                    .disabled(!model.isPaired)
            }
        }
    }

    private var roomNote: some View {
        Text("Rooms use the same delay: right-click a room. With \"Right away\", a room waits 5 minutes.")
            .foregroundStyle(model.design.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func risoRow(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title).frame(width: 64, alignment: .leading)
            control()
        }
    }

    private var statusText: String {
        if !model.isPaired { return "Not connected" }
        switch model.connection {
        case .live: return "Connected"
        case .connecting: return "Connecting…"
        case .offline(let reason): return reason
        }
    }
}

private struct ProminentButton: ViewModifier {
    let riso: Bool
    func body(content: Content) -> some View {
        if riso { content.buttonStyle(RisoButtonStyle()) } else { content.buttonStyle(.borderedProminent) }
    }
}
