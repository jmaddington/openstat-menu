import AppKit
import SwiftUI

/// Settings window content, in two panes: what the menu bar shows (applied live), and the rest.
///
/// AIDEV-NOTE: OS-SETTINGS; the menu-bar pane edits `BarSettings`, which saves each change and tells
/// MenuBarController to redraw. At least one item (or one value in the combined item) must stay
/// visible, otherwise the user loses the way back into the app (no Dock icon).
struct SettingsView: View {
    enum Pane { case menuBar, general }

    @ObservedObject var bar: BarSettings
    /// Nil when this copy can't update itself (e.g. `swift run`); the Updates section is then hidden.
    var updates: UpdateModel?
    @State var pane = Pane.menuBar

    var body: some View {
        VStack(spacing: 0) {
            Picker("Pane", selection: $pane) {
                Text("Menu Bar").tag(Pane.menuBar)
                Text("General").tag(Pane.general)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(.top, 14)

            switch pane {
            case .menuBar: MenuBarPane(bar: bar)
            case .general: GeneralPane(updates: updates)
            }
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// Settings > Menu Bar: separate items with a look each, or one combined item with chosen values.
private struct MenuBarPane: View {
    @ObservedObject var bar: BarSettings

    var body: some View {
        Form {
            Section {
                Picker("Show as", selection: Binding(get: { bar.mode }, set: { bar.setMode($0) })) {
                    Text("Separate items").tag(BarMode.separate)
                    Text("One combined item").tag(BarMode.combined)
                }
            }
            switch bar.mode {
            case .separate: separateItems
            case .combined: combinedItem
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private var separateItems: some View {
        Section("Items") {
            ForEach(bar.modules) { module in
                HStack {
                    Label(module.name, systemImage: module.symbolName)
                    Spacer()
                    if bar.isVisible(module.id) {
                        Picker("Look", selection: Binding(get: { bar.style(for: module.id) },
                                                          set: { bar.setStyle($0, moduleID: module.id) })) {
                            ForEach(BarStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        .accessibilityLabel("\(module.name) look")
                    }
                    Toggle("Show \(module.name)", isOn: Binding(get: { bar.isVisible(module.id) },
                                                                set: { bar.setEnabled($0, moduleID: module.id) }))
                        .toggleStyle(.switch).labelsHidden()
                        .disabled(bar.isLastVisible(module.id))
                }
            }
        }
    }

    @ViewBuilder private var combinedItem: some View {
        let shown = bar.visibleReadouts
        let shownKeys = Set(shown.map(\.key))
        Section {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, choice in
                HStack(spacing: 10) {
                    Label(choice.readout.name, systemImage: choice.module.symbolName)
                    Spacer()
                    rowButton("chevron.up", "Move \(choice.readout.name) left") { bar.moveReadout(choice.key, by: -1) }
                        .disabled(index == 0)
                    rowButton("chevron.down", "Move \(choice.readout.name) right") { bar.moveReadout(choice.key, by: 1) }
                        .disabled(index == shown.count - 1)
                    rowButton("minus.circle", "Remove \(choice.readout.name)") { bar.removeReadout(choice.key) }
                        .disabled(shown.count == 1)
                }
            }
            Menu("Add Value") {
                ForEach(bar.modules) { module in
                    let left = bar.allReadouts.filter { $0.module.id == module.id && !shownKeys.contains($0.key) }
                    if !left.isEmpty {
                        Section(module.name) {
                            ForEach(left) { choice in
                                Button(choice.readout.name) { bar.addReadout(choice.key) }
                            }
                        }
                    }
                }
            }
            .fixedSize()
            .disabled(shown.count == bar.allReadouts.count)
        } header: {
            Text("Values, left to right")
        }
        Section {
            Picker("Label values with", selection: Binding(get: { bar.labels }, set: { bar.setLabels($0) })) {
                ForEach(BarLabels.allCases, id: \.self) { Text($0.name).tag($0) }
            }
        } footer: {
            Text("Click a value in the menu bar for its details. macOS hides an item that doesn't fit; if this one disappears, open OpenStat again and remove a value or two.")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rowButton(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 16, height: 16).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .help(name).accessibilityLabel(name)
    }
}

/// Settings > General: login item, the administrator helper and updates.
private struct GeneralPane: View {
    var updates: UpdateModel?
    @ObservedObject private var helper = PrivilegedHelper.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        Form {
            Section {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { newValue in
                        LaunchAtLogin.setEnabled(newValue)
                        // Re-read: registration fails outside a signed .app bundle (e.g. swift run).
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
            }
            if helper.state != .unavailable {
                HelperSection(helper: helper)
            }
            if let updates {
                UpdatesSection(updates: updates)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled
            helper.refresh()
        }
        // Coming back from System Settings after approving (or not): show the new status.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            helper.refresh()
        }
    }
}

/// Settings > Updates: the two automatic toggles, the running version and a manual check.
private struct UpdatesSection: View {
    @ObservedObject var updates: UpdateModel

    var body: some View {
        Section("Updates") {
            Toggle("Check for updates automatically", isOn: $updates.automaticallyChecks)
            Toggle("Download and install updates automatically", isOn: $updates.automaticallyInstalls)
                .disabled(!updates.automaticallyChecks)
            HStack {
                Text("Version \(updates.version)").foregroundStyle(.secondary)
                Spacer()
                Button("Check Now") { updates.check() }.disabled(!updates.canCheck)
            }
        }
    }
}

/// Settings > System access: the opt-in administrator helper.
private struct HelperSection: View {
    @ObservedObject var helper: PrivilegedHelper

    var body: some View {
        Section("System access") {
            Toggle("Show all processes", isOn: Binding(
                get: { helper.state != .off },
                set: { helper.setEnabled($0) }
            ))
            VStack(alignment: .leading, spacing: 6) {
                Text(caption).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if helper.state == .needsApproval {
                    Button("Open Login Items Settings") { helper.openLoginItems() }
                }
            }
        }
    }

    private var caption: String {
        if let error = helper.lastError { return "Couldn't change the helper: \(error)" }
        switch helper.state {
        case .needsApproval:
            return "Waiting for your approval: allow OpenStat under \u{201C}Allow in the Background\u{201D} in System Settings > General > Login Items."
        case .on:
            return "A helper running as administrator lets the CPU and Memory lists include system processes. It only reads usage figures, and only for OpenStat."
        default:
            return "Without this, the CPU and Memory lists show only your own processes. Turning it on installs a small helper that runs as administrator; macOS will ask you to approve it."
        }
    }
}
