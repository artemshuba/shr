/// TWINFEELER_ANIM_INFOS pairs that the larva plays in its fight. The other pairs belong to scenes, or to states that
/// nothing starts.
package enum TwinfeelerMotion: Int, CaseIterable, Sendable {
    /// Breaks through the floor and comes down on it.
    case resurface = 1
    /// Goes back under the floor, head first.
    case burrow
    /// Crawls ahead.
    case crawl = 8
    /// Lies down again after its death cry.
    case settle = 11
    /// A hit on the crawling body.
    case recoil = 13
    /// Falls over with a cry.
    case collapse = 16
    /// Lifts the front of the body before it falls over.
    case rear
    case idle
    /// Lies still after the fall.
    case still = 22
}
