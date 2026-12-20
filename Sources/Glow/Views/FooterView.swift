import SwiftUI

@MainActor
struct FooterView: View {
    /// Screenshots for the README/website show the normal "connected" status instead of "Demo mode".
    nonisolated(unsafe) static var screenshotMode = false
    nonisolated(unsafe) static var previewUpdateDot = false
    @Environment(AppModel.self) private var model
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    /// Writes through to ServiceManagement and re-reads the real state (it can fail or need approval).
    private var launchAtLoginBinding: Binding<Bool> {
        Binding(get: { launchAtLogin }, set: { enabled in
            LaunchAtLogin.set(enabled)
            launchAtLogin = LaunchAtLogin.isEnabled
        })
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
                .shadow(color: isRiso ? .clear : statusColor, radius: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.notice ?? statusText)
                    .font(isRiso ? Riso.medium(12) : .system(size: 11.5))
                    .foregroundStyle(isRiso ? AnyShapeStyle(Riso.blue) : AnyShapeStyle(.secondary))
                    .lineLimit(2)
                if model.notice == nil, let offlineDetail {
                    Text(offlineDetail)
                        .font(isRiso ? Riso.medium(11) : .system(size: 10.5))
                        .foregroundStyle(isRiso ? AnyShapeStyle(Riso.blue.opacity(0.85)) : AnyShapeStyle(.tertiary))
                        .lineLimit(1)
                }
                if model.isBlockedByLocalNetworkPrivacy {
                    Button("Open Local Network Settings…") { AppModel.openLocalNetworkSettings() }
                        .buttonStyle(.link)
                        .font(isRiso ? Riso.bold(11) : .system(size: 11))
                }
            }
            .help([model.notice ?? statusText, model.notice == nil ? offlineDetail : nil].compactMap { $0 }.joined(separator: "\n"))
            Spacer()
            if isOffline {
                Button { model.retryNow() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Try again")
                .accessibilityLabel("Refresh")
            }
            settingsButton
        }
    }

    private var isRiso: Bool { model.design == .risograph }

    private var statusColor: Color {
        if isRiso, model.connection == .live { return Riso.blue }
        return switch model.connection {
        case .live: .green
        case .connecting: .yellow
        case .offline: .red
        }
    }

    private var isOffline: Bool {
        if case .offline = model.connection { return !model.isDemo || FooterView.screenshotMode }
        return false
    }

    /// Second line while offline: whether Glow gave up, and when the bridge last answered.
    private var offlineDetail: String? {
        guard isOffline else { return nil }
        var parts: [String] = []
        if model.retriesStopped { parts.append("Stopped trying") }
        if let seen = model.lastContact, Date().timeIntervalSince(seen) > 60 {
            parts.append("last seen \(Self.relative.localizedString(for: seen, relativeTo: Date()))")
        }
        guard !parts.isEmpty else { return nil }
        var text = parts.joined(separator: " · ")
        text = text.prefix(1).uppercased() + text.dropFirst()
        return text
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    private var statusText: String {
        switch model.connection {
        case .live: model.isDemo && !FooterView.screenshotMode ? "Demo mode" : "Hue Bridge connected"
        case .connecting: "Connecting…"
        case .offline(let reason): reason
        }
    }

    /// Opens Settings. A dot shows when a newer Glow is out.
    private var settingsButton: some View {
        let update = Updater.shared.available
        return Button { model.openSettings(.general) } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 13))
                .foregroundStyle(isRiso ? AnyShapeStyle(Riso.blue) : AnyShapeStyle(.secondary))
                .overlay(alignment: .topTrailing) {
                    if update != nil || Self.previewUpdateDot {
                        Circle().fill(isRiso ? Riso.pink : .orange).frame(width: 7, height: 7).offset(x: 3, y: -2)
                    }
                }
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(",")
        .help(update.map { "Settings: Glow \($0.version) is available" } ?? "Settings")
        .accessibilityLabel(update.map { "Settings, Glow \($0.version) is available" } ?? "Settings")
        .background {
            Button("") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
                .buttonStyle(.plain)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}
