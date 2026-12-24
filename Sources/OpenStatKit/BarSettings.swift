import Foundation

/// Whether each module has its own menu-bar item, or one wide item carries the chosen readouts.
public enum BarMode: String {
    case separate, combined
}

/// What a module's own item draws.
public enum BarStyle: String, CaseIterable {
    case icon, iconAndValue, value

    var name: String {
        switch self {
        case .icon: return "Icon"
        case .iconAndValue: return "Icon and value"
        case .value: return "Value"
        }
    }
}

/// How the combined item says which value is which.
public enum BarLabels: String, CaseIterable {
    case icons, names, none

    var name: String {
        switch self {
        case .icons: return "Icons"
        case .names: return "Names"
        case .none: return "Nothing"
        }
    }
}

/// What the menu bar shows: edited by Settings and the welcome window, drawn by `MenuBarController`.
///
/// AIDEV-NOTE: OS-BAR-SETTINGS; main thread only. Every change is saved and then reported through
/// `onChange`, so the bar follows live. The app has no Dock icon, so something must always be
/// visible: `visibleModuleIDs` and `visibleReadouts` never come back empty.
public final class BarSettings: ObservableObject {
    struct Module: Identifiable {
        let id: String
        let name: String
        let symbolName: String
        let readouts: [Readout]
    }

    /// A readout together with the module it belongs to.
    struct Choice: Identifiable {
        let key: ReadoutKey
        let module: Module
        let readout: Readout
        var id: ReadoutKey { key }
    }

    static let defaultReadouts = ["cpu.usage", "sensors.cpu", "memory.percent", "network.down", "network.up"]

    private let preferences: Preferences
    private(set) var modules: [Module] = []
    var onChange: () -> Void = {}

    @Published private(set) var mode: BarMode
    @Published private(set) var labels: BarLabels
    @Published private var enabled: [String: Bool] = [:]
    @Published private var styles: [String: BarStyle] = [:]
    @Published private var combined: [ReadoutKey]

    init(preferences: Preferences) {
        self.preferences = preferences
        mode = preferences.barMode
        labels = preferences.barLabels
        combined = (preferences.combinedReadouts ?? Self.defaultReadouts).compactMap(ReadoutKey.init(string:))
    }

    func add(_ module: Module) {
        modules.append(module)
        enabled[module.id] = preferences.isEnabled(module.id)
        styles[module.id] = preferences.barStyle(for: module.id)
    }

    // MARK: - Separate items

    /// Modules with their own item. If every one is disabled (hand-edited defaults), all of them.
    var visibleModuleIDs: [String] {
        let on = modules.map(\.id).filter { enabled[$0] == true }
        return on.isEmpty ? modules.map(\.id) : on
    }

    func isVisible(_ moduleID: String) -> Bool { visibleModuleIDs.contains(moduleID) }

    /// The last visible item can't be hidden.
    func isLastVisible(_ moduleID: String) -> Bool { visibleModuleIDs == [moduleID] }

    func setEnabled(_ on: Bool, moduleID: String) {
        enabled[moduleID] = on
        preferences.setEnabled(on, for: moduleID)
        onChange()
    }

    func style(for moduleID: String) -> BarStyle { styles[moduleID] ?? .icon }

    func setStyle(_ style: BarStyle, moduleID: String) {
        styles[moduleID] = style
        preferences.setBarStyle(style, for: moduleID)
        onChange()
    }

    // MARK: - Combined item

    func setMode(_ mode: BarMode) {
        self.mode = mode
        preferences.barMode = mode
        onChange()
    }

    func setLabels(_ labels: BarLabels) {
        self.labels = labels
        preferences.barLabels = labels
        onChange()
    }

    var allReadouts: [Choice] {
        modules.flatMap { module in
            module.readouts.map { Choice(key: ReadoutKey(module.id, $0.id), module: module, readout: $0) }
        }
    }

    /// The combined item's readouts in the user's order. Saved keys this version doesn't know are
    /// skipped; if none are left, the defaults (or failing that the first readout) stand in.
    var visibleReadouts: [Choice] {
        let all = Dictionary(uniqueKeysWithValues: allReadouts.map { ($0.key, $0) })
        let chosen = combined.compactMap { all[$0] }
        if !chosen.isEmpty { return chosen }
        let fallback = Self.defaultReadouts.compactMap(ReadoutKey.init(string:)).compactMap { all[$0] }
        return fallback.isEmpty ? Array(allReadouts.prefix(1)) : fallback
    }

    func addReadout(_ key: ReadoutKey) {
        let current = visibleReadouts.map(\.key)
        guard !current.contains(key) else { return }
        setReadouts(current + [key])
    }

    /// Removing the last readout is ignored: the item would be empty.
    func removeReadout(_ key: ReadoutKey) {
        let rest = visibleReadouts.map(\.key).filter { $0 != key }
        if !rest.isEmpty { setReadouts(rest) }
    }

    /// Move a readout `offset` places (-1 = one to the left); ignored past either end.
    func moveReadout(_ key: ReadoutKey, by offset: Int) {
        var keys = visibleReadouts.map(\.key)
        guard let from = keys.firstIndex(of: key), keys.indices.contains(from + offset) else { return }
        keys.remove(at: from)
        keys.insert(key, at: from + offset)
        setReadouts(keys)
    }

    private func setReadouts(_ keys: [ReadoutKey]) {
        combined = keys
        preferences.combinedReadouts = keys.map(\.string)
        onChange()
    }
}
