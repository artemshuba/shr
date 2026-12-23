/// Gfx_MapMsg_Draw for untimed pages. Every page waits for the action button.
///
/// The original types a page out and lets the first press complete it. SHR shows the whole page at once.
struct MessageReader: Sendable {
    private let pages: [String]
    private var page = 0
    /// The original spends one call on the setup of each page.
    private var isOpen = false

    var subtitle: String? { isOpen ? pages[page] : nil }

    init(_ pages: [String]) {
        precondition(!pages.isEmpty)
        self.pages = pages
    }

    /// Returns true once the last page is confirmed.
    mutating func tick(confirm: Bool) -> Bool {
        guard isOpen else {
            isOpen = true
            return false
        }
        guard confirm else { return false }

        isOpen = false
        guard page + 1 < pages.count else { return true }

        page += 1
        return false
    }
}
