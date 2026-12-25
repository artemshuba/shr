import Foundation

/// The pictures of the lightning, its sparks and its flashes, and of the fire that falls when the boss dies, one above
/// the other in one image.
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

        /// The palette of its packets. `field_E` of the sparks of lightning picks the second one, and so do the bolts.
        fileprivate var palette: Int {
            switch self {
            case .bolt, .sparks, .flash: 1
            case .flames, .streaks: 0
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
    package static let height = side * Sheet.allCases.count
    /// RGBA
    package let rgba: [UInt8]

    init(_ library: Library) throws {
        var image = [UInt8]()
        for sheet in Sheet.allCases {
            let atlas = try Atlas(library.file(sheet.file))
            guard atlas.width == Self.side, atlas.height == Self.side, atlas.palettes > sheet.palette else {
                throw FormatError("Unexpected picture of lightning.")
            }

            let x = sheet.palette % atlas.columns * atlas.width, y = sheet.palette / atlas.columns * atlas.height
            for row in 0..<Self.side {
                let start = ((y + row) * atlas.atlasWidth + x) * 4
                image += atlas.rgba[start..<start + Self.side * 4]
            }
        }
        rgba = image
    }
}
