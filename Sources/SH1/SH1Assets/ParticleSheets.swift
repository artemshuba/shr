/// The pictures of the particles that the functions of a map draw, one above the other in one image.
package struct ParticleSheets: Sendable {
    /// A picture in one of its palettes.
    package enum Sheet: CaseIterable, Sendable {
        /// The fumes among the effects of BLD.TIM.
        case fumes
        /// The round light of BG_ETC.TIM.
        case glow
        /// WATER.TIM: what floats on the water and splashes, and the running water itself.
        case drops, stream
        /// ENBAN.TIM: the lights in the sky.
        case lights

        fileprivate var file: String {
            switch self {
            case .fumes: "TIM/BLD.TIM"
            case .glow: "TIM/BG_ETC.TIM"
            case .drops, .stream: "TIM/WATER.TIM"
            case .lights: "TIM/ENBAN.TIM"
            }
        }

        /// The packets name it by its line in the memory of the PS1.
        fileprivate var palette: Int {
            switch self {
            case .fumes: 4
            case .glow: 6
            case .drops, .lights: 0
            case .stream: 1
            }
        }

        fileprivate var width: Int { self == .fumes || self == .glow ? ParticleSheets.width : 128 }
        fileprivate var height: Int { self == .fumes ? 256 : 128 }
    }

    package static let width = 256
    package static let height = Sheet.allCases.map(\.height).reduce(0, +)

    /// RGBA
    package let rgba: [UInt8]

    init(_ library: Library) throws {
        var image = [UInt8]()
        for sheet in Sheet.allCases {
            let atlas = try Atlas(library.file(sheet.file))
            guard atlas.width == sheet.width, atlas.height == sheet.height, atlas.palettes > sheet.palette else {
                throw FormatError("Unexpected picture of particles.")
            }

            let x = sheet.palette % atlas.columns * atlas.width, y = sheet.palette / atlas.columns * atlas.height
            let rest = [UInt8](repeating: 0, count: (Self.width - sheet.width) * 4)
            for row in 0..<sheet.height {
                let start = ((y + row) * atlas.atlasWidth + x) * 4
                image += atlas.rgba[start..<start + sheet.width * 4]
                image += rest
            }
        }
        rgba = image
    }

    /// The first line of a picture.
    package static func line(of sheet: Sheet) -> Int {
        Sheet.allCases.prefix { $0 != sheet }.map(\.height).reduce(0, +)
    }
}
