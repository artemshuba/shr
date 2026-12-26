/// The pictures of a ``PaintedGround``, one above the other in one image.
package struct PaintedGroundSheet: Sendable {
    /// How many layers the light on the lighthouse has on the European disc.
    static let lightLayers = 7
    /// The part of GROUND.TIM that each stage of the ground shows, by its page.
    private static let stagePages = [0, 0, 1, 2, 2]

    package static let side = 256

    package let height: Int
    /// RGBA
    package let rgba: [UInt8]

    /// - Returns: Nil for a map whose ground stays as it is.
    init?(_ look: PaintedGround.Look?, library: Library) throws {
        switch look {
        case .light: try self.init(light: IndexedPicture(library.file("TIM/LHEFFECT.TIM")))
        case .changing: try self.init(ground: IndexedPicture(library.file("TIM/GROUND.TIM")))
        case nil: return nil
        }
    }

    /// The sign on the lighthouse. func_800D2170 of MAP6_S02 spreads each layer a little more than the one below.
    private init(light picture: IndexedPicture) throws {
        guard picture.width == Self.side, picture.height == Self.side, picture.palettes == 1 else {
            throw FormatError("Unexpected picture of a light.")
        }

        var picture = picture, image = [UInt8]()
        for layer in 0..<Self.lightLayers {
            if layer > 0 { picture.spread() }
            image += picture.painted(columns: 0..<Self.side, palette: 0)
        }
        rgba = image
        height = Self.side * Self.lightLayers
    }

    private init(ground picture: IndexedPicture) throws {
        let pages = (Self.stagePages.max() ?? 0) + 1
        guard picture.width == Self.side * pages, picture.height == Self.side,
            picture.palettes == Self.stagePages.count
        else { throw FormatError("Unexpected picture of the ground.") }

        rgba = Self.stagePages.enumerated().flatMap { stage, page in
            picture.painted(columns: page * Self.side..<(page + 1) * Self.side, palette: stage)
        }
        height = Self.side * Self.stagePages.count
    }
}
