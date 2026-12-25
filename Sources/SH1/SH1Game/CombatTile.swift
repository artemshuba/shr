/// BLD.TIM occupies one 256 × 256 indexed page. Tile coordinates denote
/// texel centres. The two tables come from the UV writes in func_80060044
/// and func_800611C0, in POLY_FT4 corner order.
package struct CombatTile: Sendable, Equatable {
    package enum Kind: Int, Sendable { case flash, smoke, blood, stain }
    package let kind: Kind
    let column, row, orientation: Int
    package let intensity: Int
    package var palette = 0
    var side = 32

    // The expanded TIM contains 4 × 4 copies of the same indexed page.
    package var pageOrigin: SIMD2<Int> { [(palette & 3) * 256, (palette >> 2) * 256] }

    private static let blood = [
        [0, 2, 1, 3], [2, 0, 3, 1], [2, 3, 0, 1], [0, 1, 2, 3],
        [3, 1, 2, 0], [1, 3, 0, 2], [1, 0, 3, 2], [3, 2, 1, 0],
    ]
    private static let stain = [
        [0, 1, 2, 3], [1, 0, 3, 2], [1, 3, 0, 2], [0, 2, 1, 3],
        [3, 2, 1, 0], [2, 3, 0, 1], [2, 0, 3, 1], [3, 1, 2, 0],
    ]

    package func texel(_ index: Int) -> SIMD2<Int> {
        let corner =
            switch kind {
            case .flash: index ^ orientation
            case .smoke: index
            case .blood: Self.blood[orientation][index]
            case .stain: Self.stain[orientation][index]
            }
        return SIMD2(column * side + (corner & 1) * (side - 1), row * side + (corner >> 1) * (side - 1))
    }
}

extension CombatEffects.Flash {
    package var tile: CombatTile {
        CombatTile(kind: .flash, column: 7, row: 4, orientation: mirrored ? 1 : 0, intensity: 48, palette: 3)
    }
}

extension CombatEffects.Sprite {
    package var tile: CombatTile {
        CombatTile(
            kind: smoke ? .smoke : .blood, column: column, row: row,
            orientation: smoke ? 0 : pattern >> 3, intensity: intensity,
            palette: smoke ? 4 : blood.palette)
    }
}

extension ParasiteFumes.Puff {
    /// The same pictures as the smoke of a gun.
    package var tile: CombatTile {
        CombatTile(kind: .smoke, column: 7, row: 5 + picture, orientation: 0, intensity: intensity, palette: 4)
    }
}

extension CombatEffects.Stain {
    package var tile: CombatTile {
        CombatTile(
            kind: .stain, column: column, row: row, orientation: pattern & 7,
            intensity: intensity, palette: blood.palette)
    }
}
