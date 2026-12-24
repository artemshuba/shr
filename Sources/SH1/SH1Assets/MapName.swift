/// One of the 43 maps by the name of its file, such as MAP0_S01.BIN.
package struct MapName: Sendable, Hashable {
    package let chapter, section: Int

    /// The path of its overlay on the disc.
    package var file: String { "VIN/MAP\(chapter)_S\(section < 10 ? "0" : "")\(section).BIN" }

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
}
