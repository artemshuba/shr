import Foundation

/// The pictures of the lightning, its sparks and its flashes, and of the fire that falls when a boss dies, one above the
/// other in one image. The lightning is there in the colors of both bosses.
package struct LightningSheets: Sendable {
    package enum Sheet: Int, CaseIterable, Sendable {
        /// A piece of lightning, BOSEF00.TIM.
        case bolt
        /// Sparks, EF1.TIM.
        case sparks
        /// The flash at Harry's chest, ELAST3.TIM.
        case flash
        /// Fire on the ground and its sparks, ELAST.TIM.
        case flames
        /// Fire that falls and what comes off it, ELAST2.TIM.
        case streaks

        /// Whether each boss has a palette of its own for it. The fire has only one.
        fileprivate var variesByBoss: Bool {
            switch self {
            case .bolt, .sparks, .flash: true
            case .flames, .streaks: false
            }
        }

        fileprivate var file: String {
            switch self {
            case .bolt: "TIM/BOSEF00.TIM"
            case .sparks: "TIM/EF1.TIM"
            case .flash: "TIM/ELAST3.TIM"
            case .flames: "TIM/ELAST.TIM"
            case .streaks: "TIM/ELAST2.TIM"
            }
        }

        /// The texture page that the map loads it to.
        init?(page: Int) {
            switch page {
            case 53: self = .bolt
            case 54: self = .sparks
            case 55: self = .flames
            case 56: self = .streaks
            case 57: self = .flash
            default: return nil
            }
        }
    }

    package static let side = 256
    package static let height = side * places.count
    /// What the image holds from the top. The pictures that vary come once for each palette.
    private static let places: [(sheet: Sheet, palette: Int)] = Sheet.allCases.flatMap { sheet in
        (0..<(sheet.variesByBoss ? LightningAssets.palettes : 1)).map { (sheet, $0) }
    }

    /// RGBA
    package let rgba: [UInt8]

    init(_ library: Library) throws {
        var image = [UInt8]()
        for (sheet, palette) in Self.places {
            let atlas = try Atlas(library.file(sheet.file))
            guard atlas.width == Self.side, atlas.height == Self.side, atlas.palettes > palette else {
                throw FormatError("Unexpected picture of lightning.")
            }

            let pixels = atlas.unpacked()
            let x = palette % atlas.columns * atlas.width, y = palette / atlas.columns * atlas.height
            for row in 0..<Self.side {
                let start = ((y + row) * atlas.atlasWidth + x) * 4
                image += pixels[start..<start + Self.side * 4]
            }
        }
        rgba = image
    }

    /// The first line of a picture.
    package static func line(of sheet: Sheet, palette: Int) -> Int {
        let place = places.firstIndex { $0.sheet == sheet && (!sheet.variesByBoss || $0.palette == palette) }
        return (place ?? 0) * side
    }
}
