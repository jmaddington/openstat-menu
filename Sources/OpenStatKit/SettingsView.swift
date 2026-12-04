import SwiftUI

/// Settings window content: per-module show/hide (applied live) and Launch at Login.
///
/// AIDEV-NOTE: OS-SETTINGS; toggles go through MenuBarController.setEnabled so the status item
/// appears/disappears immediately and the choice persists in Preferences. At least one module must
/// stay visible, otherwise the user loses every way back into the app (no Dock icon).
struct SettingsView: View {
    struct Entry: Identifiable {
        let id: String
        let name: String
    }

    let entries: [Entry]
    let isEnabled: (String) -> Bool
    let setEnabled: (String, Bool) -> Void
    /// Nil when this copy can't update itself (e.g. `swift run`); the Updates section is then hidden.
    var updates: UpdateModel?

    @State private var enabled: [String: Bool] = [:]
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        Form {
            Section("Menu bar items") {
                ForEach(entries) { entry in
                    Toggle(entry.name, isOn: binding(for: entry.id))
                        .disabled(isLastEnabled(entry.id))
                }
            }
            Section("General") {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { newValue in
                        LaunchAtLogin.setEnabled(newValue)
                        // Re-read: registration fails outside a signed .app bundle (e.g. swift run).
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
            }
            if let updates {
                UpdatesSection(updates: updates)
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            enabled = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, isEnabled($0.id)) })
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    private func isLastEnabled(_ id: String) -> Bool {
        enabled[id] == true && enabled.values.filter { $0 }.count == 1
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { enabled[id] ?? true },
            set: { newValue in
                enabled[id] = newValue
                setEnabled(id, newValue)
            }
        )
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
