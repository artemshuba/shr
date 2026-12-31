import SH1Game

/// An entry of a ``HostPage`` and what it does.
struct HostSetting {
    let entry: SettingsPage.Entry
    /// Gets the number of the word that the player has chosen, or 0 for something that just happens.
    let change: @MainActor (Int) -> Void

    init(_ entry: SettingsPage.Entry, change: @escaping @MainActor (Int) -> Void = { _ in }) {
        self.entry = entry
        self.change = change
    }

    static func toggle(
        _ id: String, _ title: String, isOn: Bool, isEnabled: Bool = true, note: String? = nil,
        change: @escaping @MainActor (Bool) -> Void
    ) -> Self {
        Self(.toggle(id, title, isOn: isOn, isEnabled: isEnabled, note: note)) { change($0 != 0) }
    }

    static func choice<Value: Equatable & Sendable>(
        _ id: String, _ title: String, _ values: KeyValuePairs<String, Value>, current: Value, isEnabled: Bool = true,
        change: @escaping @MainActor (Value) -> Void
    ) -> Self {
        choice(id, title, values.map { ($0.key, $0.value) }, current: current, isEnabled: isEnabled, change: change)
    }

    /// One of several values, each with its word. The current one can be missing among them.
    static func choice<Value: Equatable & Sendable>(
        _ id: String, _ title: String, _ values: [(key: String, value: Value)], current: Value, isEnabled: Bool = true,
        change: @escaping @MainActor (Value) -> Void
    ) -> Self {
        let selected = values.firstIndex { $0.value == current } ?? 0
        return Self(SettingsPage.Entry(id, title, .choice(values.map(\.key), selected: selected), isEnabled: isEnabled))
        {
            if values.indices.contains($0) { change(values[$0].value) }
        }
    }

    /// Something that happens at once.
    static func action(
        _ id: String, _ title: String, isEnabled: Bool = true, note: String? = nil,
        perform: @escaping @MainActor () -> Void
    ) -> Self {
        Self(SettingsPage.Entry(id, title, .action, isEnabled: isEnabled, note: note)) { _ in perform() }
    }

    static func link(_ title: String, to page: HostPage.ID) -> Self {
        Self(SettingsPage.Entry(page.rawValue, title, .link(page.rawValue)))
    }
}
