import AppKit
import SwiftUI

/// First-launch window: what OpenStat is, which items to show, and the two optional extras.
///
/// AIDEV-NOTE: OS-WELCOME; shown once (Preferences.welcomeShown) or with the `--welcome` launch
/// argument. Item chips apply live so the menu bar changes as you click; launch-at-login and the
/// administrator helper apply only on "Get Started", so System Settings never opens mid-welcome.
struct WelcomeView: View {
    struct Item: Identifiable {
        let id: String
        let name: String
        let symbol: String
    }

    let items: [Item]
    let isEnabled: (String) -> Bool
    let setEnabled: (String, Bool) -> Void
    /// False hides the system-processes option (helper not in this build).
    let helperAvailable: Bool
    /// (launchAtLogin, installHelper)
    let finish: (Bool, Bool) -> Void

    @State private var enabled: [String: Bool] = [:]
    @State private var launchAtLogin = true
    @State private var installHelper = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().interpolation(.high).frame(width: 88, height: 88)
                Text("Welcome to OpenStat").font(.system(size: 24, weight: .bold))
                Text("Your Mac's vital signs, in the menu bar.\nClick any icon for the detail.")
                    .font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.top, 30).padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 8) {
                caption("Show in the menu bar")
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(items) { item in
                        Chip(item: item, isOn: enabled[item.id] ?? true, locked: isLast(item.id)) {
                            let now = !(enabled[item.id] ?? true)
                            enabled[item.id] = now
                            setEnabled(item.id, now)
                        }
                    }
                }
            }
            .padding(.horizontal, 28)

            VStack(alignment: .leading, spacing: 12) {
                option("Open at login", "Start OpenStat whenever you sign in.", isOn: $launchAtLogin)
                if helperAvailable {
                    option("Show system processes",
                           "Installs a small helper that runs as administrator, so the CPU and Memory lists cover every process. macOS will ask you to approve it.",
                           isOn: $installHelper)
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.055)))
            .padding(.horizontal, 28).padding(.top, 20)

            Button { finish(launchAtLogin, installHelper) } label: {
                Text("Get Started").font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.horizontal, 28).padding(.top, 22)

            Text("Change any of this later: right-click an icon, then Settings.")
                .font(.system(size: 11)).foregroundStyle(.tertiary)
                .padding(.top, 10).padding(.bottom, 22)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            enabled = Dictionary(uniqueKeysWithValues: items.map { ($0.id, isEnabled($0.id)) })
        }
    }

    private func isLast(_ id: String) -> Bool {
        enabled[id] == true && enabled.values.filter { $0 }.count == 1
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.5)
            .foregroundStyle(.secondary)
    }

    private func option(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
    }
}

/// One menu-bar item as a pick-me tile: its symbol and name, filled when it will be shown.
private struct Chip: View {
    let item: WelcomeView.Item
    let isOn: Bool
    /// The last item still on can't be turned off (the app would have no way back in).
    let locked: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: item.symbol).font(.system(size: 12, weight: .medium)).frame(width: 16)
                Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .foregroundStyle(isOn ? Color.white : Color.secondary)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isOn ? Color.accentColor.opacity(hovering ? 0.85 : 1) : Color.primary.opacity(hovering ? 0.10 : 0.055)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .onHover { hovering = $0 }
        .help(locked ? "At least one item stays in the menu bar." : (isOn ? "Hide \(item.name)" : "Show \(item.name)"))
        .accessibilityLabel(item.name)
        .accessibilityValue(isOn ? "Shown" : "Hidden")
    }
}
