/// The picture that the model of a thing takes its colors from, by the place in the memory of the graphics chip that its
/// faces name.
struct ItemSheet {
    /// The three pictures that the inventory keeps loaded.
    private enum Page: Int {
        /// TIM00.TIM: weapons, ammunition and medicine.
        case common = 15
        /// One of TIM01.TIM to TIM06.TIM: what a chapter needs.
        case chapter = 14
        /// TIM07.TIM: what comes after the first ending.
        case extra = 13
    }

    private static let pageMask = 31
    /// The palettes of the inventory start at this row.
    private static let firstRow = 480
    private static let rowShift = 6, rowMask = 15
    /// TIM07.TIM fills the right half of its page: D_800A9074.
    private static let extraColumn = 128

    private let page: Page
    private let palette: Int

    /// What the texels of the faces count from, in the picture.
    var origin: SIMD2<Int> { page == .extra ? [Self.extraColumn, 0] : .zero }

    init(palette: Int, page: Int) throws {
        guard let page = Page(rawValue: page & Self.pageMask) else { throw FormatError("Unknown picture of an item.") }

        self.page = page
        // One model names the row in the file itself.
        self.palette = palette >> Self.rowShift & Self.rowMask
    }

    /// - Parameter mixes: Whether the thing mixes the colors that are marked for it.
    func picture(for map: MapName, mixes: Bool, in library: Library) throws -> DiscPicture {
        let number =
            switch page {
            case .common: 0
            case .chapter: Self.chapterPicture(for: map)
            case .extra: 7
            }
        let size = page == .extra ? SIMD2(128, 256) : SIMD2(256, 256)
        return try library.picture(
            "ITEM/TIM0\(number).TIM", palette: palette, origin: .zero, size: size, mixes: mixes)
    }

    /// GameFs_ItemTextureLoad.
    private static func chapterPicture(for map: MapName) -> Int {
        switch (map.chapter, map.section) {
        case (1, 0...3), (1, 5): 1
        case (3, _), (4, 4): 3
        case (5, _), (6, _): 4
        case (7, 0...1): 5
        case (7, _): 6
        // Chapters 0, 2 and 4, and the way back from the school.
        default: 2
        }
    }
}
