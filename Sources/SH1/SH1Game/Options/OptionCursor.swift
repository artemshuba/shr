/// The line under the selected entry of a list, which takes a few pictures to its next place.
package struct OptionCursor: Equatable, Sendable {
    /// LINE_CURSOR_TIMER_MAX
    package static let length = 8

    package private(set) var selected = 0
    package private(set) var previous = 0
    /// `g_Options_SelectionHighlightTimer`
    package private(set) var timer = 0

    /// The buttons of a list work only while the line stands still.
    var isStill: Bool { timer == Self.length }

    mutating func advance() {
        timer = min(timer + 1, Self.length)
        if isStill { previous = selected }
    }

    mutating func move(to entry: Int) {
        selected = entry
        timer = 0
    }
}
