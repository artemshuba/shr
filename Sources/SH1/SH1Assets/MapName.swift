/// One of the 43 maps by the name of its file, such as MAP0_S01.BIN.
package struct MapName: Sendable, Hashable {
    package let chapter, section: Int

    /// Such as `MAP0_S01`.
    package var id: String { "MAP\(chapter)_S\(section < 10 ? "0" : "")\(section)" }
    /// The path of its overlay on the disc.
    package var file: String { "VIN/\(id).BIN" }

    package init(_ chapter: Int, _ section: Int) {
        self.chapter = chapter
        self.section = section
    }
}

extension MapName {
    private static let sections = [3, 7, 5, 7, 7, 4, 6, 4]

    /// In the order of the story.
    package static let all = sections.enumerated().flatMap { chapter, count in
        (0..<count).map { MapName(chapter, $0) }
    }
    /// Files without a map in them. No door leads there, and three of them only have a page that says "NO_STAGE!".
    private static let blanks: Set<Self> = [Self(1, 4), Self(2, 3), Self(4, 0), Self(4, 6), Self(6, 5)]

    /// Whether the game never goes there.
    package var isBlank: Bool { Self.blanks.contains(self) }
}

extension MapName {
    /// The songs that a function of the map chooses besides the one that its header names. In a map whose header names
    /// none, `Map_BgmSongChange` has the choice, and the first one is a guess until ``MapCode/song(in:)`` answers.
    var chosenSongs: [Int] {
        switch (chapter, section) {
        // 9 while Harry talks to Cybil and 30 for the fight. It asks for a third one after the fight, but keeps it
        // silent.
        case (0, 1): [9, 30]
        case (3, 2): [8, 2]
        case (3, 6): [25, 16]
        case (5, 2): [29, 6, 7]
        case (6, 1): [23, 20]
        case (7, 1), (7, 2): [14, 15, 22]
        // Map_FinalBossBgmSongChange has it for the Incubus.
        case (7, 3): [40]
        default: []
        }
    }
}
