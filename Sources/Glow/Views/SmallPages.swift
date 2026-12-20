import SwiftUI

/// Rename a lamp (only in Glow). Shown inside the popover; system alerts don't work reliably there.
@MainActor
struct RenameView: View {
    @Environment(AppModel.self) private var model
    let lampID: String
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "Rename Lamp")
            if let lamp = model.lamps[lampID] {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(lamp.hueName, text: $name)
                        .textFieldStyle(.roundedBorder)
                        .focused($focused)          // Return triggers Save (default action)
                    Text("This name is only used in Glow. Leave it empty to use the Hue name, \"\(lamp.hueName)\".")
                        .font(model.design == .risograph ? Riso.medium(12) : .system(size: 11.5))
                        .foregroundStyle(model.design.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("Cancel") { model.page = .lights }
                        Button("Save") { save(lamp) }
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
                .onAppear {
                    name = model.displayName(lamp)
                    focused = true
                }
            } else {
                Text("This lamp is no longer available.")
                    .font(.system(size: 12)).foregroundStyle(model.design.secondary)
                    .padding(18)
            }
        }
    }

    private func save(_ lamp: Lamp) {
        model.rename(lamp, to: name)
        model.page = .lights
    }
}
