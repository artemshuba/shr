import SH1Assets

/// Gfx_MapMsg_Draw for the pages of a map. The first press completes a page, the next one turns it. A few pages turn on
/// their own.
struct MessageReader: Sendable {
    private let pages: [StoryPage]
    private var index = 0
    /// Q12 seconds that the page has been on.
    private var elapsed = 0
    /// Nil while the original spends one call on the setup of a page.
    private(set) var rollout: TextRollout?

    var page: StoryPage? { rollout == nil ? nil : pages[index] }
    var subtitle: String? { page?.text }

    init(_ pages: [StoryPage]) {
        precondition(!pages.isEmpty)
        self.pages = pages
    }

    /// Returns true once the last page is over.
    mutating func tick(raw: Int, confirm: Bool) -> Bool {
        guard var typing = rollout else {
            rollout = TextRollout(pages[index].text)
            elapsed = 0
            return false
        }

        elapsed += raw
        guard typing.isComplete && turns(confirm: confirm) else {
            typing.advance(raw: raw)
            if confirm { typing.complete() }
            rollout = typing
            return false
        }

        rollout = nil
        guard index + 1 < pages.count else { return true }

        index += 1
        return false
    }

    private func turns(confirm: Bool) -> Bool {
        confirm && pages[index].isSkippable
            || pages[index].duration.map { elapsed >= Int($0 * 4096) } == true
    }
}
