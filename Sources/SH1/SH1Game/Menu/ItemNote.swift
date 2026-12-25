import SH1Assets

/// What the inventory says about a thing: Gfx_Inventory_ItemDescriptionDraw. The words roll out one letter after another.
package struct ItemNote: Sendable {
    /// `sysStateSteps[1]`
    private enum Step: Sendable {
        case name, text, done, refused, tooDark
    }

    package enum Line: Sendable, Equatable {
        /// The description, as far as this many letters.
        case text(Int)
        case cannotUse, tooDark
    }

    /// More letters than a text has.
    private static let all = 100
    /// Letters of a description with each picture.
    private static let textSpeed = 2

    private var step = Step.name
    private var letters = 0
    /// The one that the words belong to.
    private var last: StoryItem?
    /// The thing that is named. Nil while nothing is.
    package private(set) var item: StoryItem?
    package private(set) var nameLength = 0
    package private(set) var line: Line?

    /// - Parameters:
    ///   - item: The thing that is selected, or the one in Harry's hands while something else is.
    ///   - isShown: Whether the words show.
    ///   - lengths: The letters of its name and of its description.
    mutating func tick(_ item: StoryItem?, isShown: Bool, lengths: (name: Int, text: Int)) {
        if item == nil || item != last {
            step = .name
            letters = 0
        }
        self.item = isShown ? item : nil
        line = nil
        guard isShown, let item else { return }

        last = item
        nameLength = Self.all
        switch step {
        case .name:
            letters += 1
            nameLength = letters
            if letters > lengths.name {
                step = .text
                letters = 0
            }
        case .text:
            letters += Self.textSpeed
            line = .text(letters)
            if letters > lengths.text { step = .done }
        case .done: line = .text(Self.all)
        case .refused: line = .cannotUse
        case .tooDark: line = .tooDark
        }
    }

    mutating func refuse() { step = .refused }

    mutating func complainOfDarkness() { step = .tooDark }

    /// The words roll out again once the menu is back.
    mutating func rewind() { letters = 0 }
}
