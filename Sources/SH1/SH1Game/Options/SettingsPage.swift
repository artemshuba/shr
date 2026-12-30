/// A page of settings that the original does not have. The host says what is on it and does what the player chooses,
/// so that every page looks and works the same.
package struct SettingsPage: Equatable, Sendable, Identifiable {
    package struct Entry: Equatable, Sendable, Identifiable {
        package enum Kind: Equatable, Sendable {
            /// One of several words, from left to right.
            case choice([String], selected: Int)
            /// Something that happens at once.
            case action
            /// Leads to another page.
            case link(SettingsPage.ID)
        }

        package let id: String
        package let title: String
        package var kind: Kind
        /// One that is off now is gray. The line passes it by, unless it has a note that says why.
        package let isEnabled: Bool
        /// What the entry does, in a line or two. It shows while the entry is selected.
        package let note: String?

        /// Whether the line stops at the entry.
        package var canBeSelected: Bool { isEnabled || note != nil }

        package init(_ id: String, _ title: String, _ kind: Kind, isEnabled: Bool = true, note: String? = nil) {
            self.id = id
            self.title = title
            self.kind = kind
            self.isEnabled = isEnabled
            self.note = note
        }

        package static func toggle(
            _ id: String, _ title: String, isOn: Bool, isEnabled: Bool = true, note: String? = nil
        ) -> Self {
            Self(id, title, .choice(["Off", "On"], selected: isOn ? 1 : 0), isEnabled: isEnabled, note: note)
        }
    }

    package let id: String
    package let title: String
    package var entries: [Entry]
    /// Whether the main page of the options leads here. Other pages are behind a link.
    package let isListed: Bool

    package init(_ id: String, title: String, isListed: Bool = true, entries: [Entry]) {
        self.id = id
        self.title = title
        self.isListed = isListed
        self.entries = entries
    }
}
