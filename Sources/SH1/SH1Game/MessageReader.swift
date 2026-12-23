/// Gfx_MapMsg_Draw for untimed pages. The first press completes a page, the next one turns it.
struct MessageReader: Sendable {
    private let pages: [String]
    private var page = 0
    /// Nil while the original spends one call on the setup of a page.
    private(set) var rollout: TextRollout?

    var subtitle: String? { rollout == nil ? nil : pages[page] }

    init(_ pages: [String]) {
        precondition(!pages.isEmpty)
        self.pages = pages
    }

    /// Returns true once the last page is confirmed.
    mutating func tick(raw: Int, confirm: Bool) -> Bool {
        guard var typing = rollout else {
            rollout = TextRollout(pages[page])
            return false
        }
        guard confirm && typing.isComplete else {
            typing.advance(raw: raw)
            if confirm { typing.complete() }
            rollout = typing
            return false
        }

        rollout = nil
        guard page + 1 < pages.count else { return true }

        page += 1
        return false
    }
}
