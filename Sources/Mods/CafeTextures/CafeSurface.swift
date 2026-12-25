import SH1Assets
import SH1Rendering

/// The materials of the Café 5to2 that ``CafeTextures`` has a pattern for.
enum CafeSurface: CaseIterable {
    case floor, panelling, uprightBoards, upholstery, counter, ceiling

    var palettes: [TexturePalette] {
        switch self {
        case .floor: [TexturePalette("THRCF1", 0)]
        case .panelling: [TexturePalette("THRCF1", 2)]
        case .uprightBoards: [TexturePalette("THRCF4", 3)]
        case .upholstery: [TexturePalette("THRCF4", 2)]
        case .counter: [TexturePalette("THRCF1", 5), TexturePalette("THRCF4", 4)]
        case .ceiling: [TexturePalette("THRCF1", 3)]
        }
    }

    /// Where a corner lies in the pattern. Positions are in metres.
    func coordinates(_ corner: MapScene.Corner, in atlas: Atlas) -> SIMD2<Float> {
        let p = corner.position
        return switch self {
        case .floor, .ceiling:
            // The 4 × 4 tiles repeat every two metres, across all triangles of the floor.
            [p.x / 2, -p.z / 2]
        case .panelling:
            [(p.x - p.z) / 2, -p.y / 2]
        case .uprightBoards:
            [(p.y + 0.25 * (p.x + p.z)) / 2, (p.x - p.z) / 1.5]
        case .counter:
            [(p.x + p.y) / 1.5, (p.y - p.z) / 1.5]
        case .upholstery:
            // Follows the furniture even where a copy is rotated: once every 96 pixels of the texture.
            corner.uv * SIMD2(Float(atlas.atlasWidth), Float(atlas.atlasHeight)) / 96
        }
    }
}
