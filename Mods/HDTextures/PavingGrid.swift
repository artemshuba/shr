import SH1Assets
import simd

/// The slabs of the sidewalk: a sheet with one square for each cell of the page, row by row.
struct PavingGrid: Decodable {
    /// The side of a cell of the page, in texels.
    static let cell = 32

    private static let sides = 1...32, lastOrigin = 224
    private static let mostPanels = 2
    /// How much more a slab faces up than aside.
    private static let slope: Float = 2
    /// Keeps a corner inside its cell, whose number is the whole part of the coordinate.
    private static let inside: ClosedRange<Float> = 0.001...0.999

    /// Columns and rows of the sheet.
    let grid: SIMD2<Int>
    /// Where the cells of this palette begin on the sheet.
    let firstRow: Int
    /// The upper left corners of the cells on the page.
    let origins: [SIMD2<Int>]
    /// Between which heights the slabs lie, in metres.
    let heightMeters: SIMD2<Float>
    /// The covers in the slabs, which get no cracks: their middle and half their size, in cells of the sheet.
    let panels: [SIMD4<Float>]?

    var isValid: Bool {
        guard Self.sides.contains(grid.x), Self.sides.contains(grid.y), (0..<grid.y).contains(firstRow),
            heightMeters.x <= heightMeters.y, !origins.isEmpty, origins.count <= (grid.y - firstRow) * grid.x,
            Set(origins).count == origins.count, (panels ?? []).count <= Self.mostPanels
        else { return false }

        return (panels ?? []).allSatisfy { isInside($0) }
            && origins.allSatisfy { origin in
                [origin.x, origin.y].allSatisfy { (0...Self.lastOrigin).contains($0) && $0.isMultiple(of: Self.cell) }
            }
    }

    /// - Parameter bounds: The least and the greatest texel of a triangle. Some go one texel beyond their cell, so its
    ///   middle decides.
    func cell(at bounds: SIMD4<Int>) -> Int? {
        let origin = SIMD2(bounds.x + bounds.z, bounds.y + bounds.w) / (2 * Self.cell) &* Self.cell
        return origins.firstIndex(of: origin)
    }

    /// Leaves out the upright faces and the objects above the ground that share the palette.
    func covers(_ triangle: ArraySlice<MapScene.Corner>) -> Bool {
        let points = triangle.map(\.position), heights = points.map(\.y)
        let normal = simd_cross(points[1] - points[0], points[2] - points[0])
        return normal.y > Self.slope * simd_length(SIMD2(normal.x, normal.z))
            && heights.allSatisfy { heightMeters.x <= $0 && $0 <= heightMeters.y }
    }

    /// Where a corner lies on the sheet, in cells.
    /// - Parameters:
    ///   - texel: On the page.
    ///   - index: Of the cell in ``origins``.
    func place(of texel: SIMD2<Float>, in index: Int) -> SIMD2<Float> {
        let share = (texel - SIMD2<Float>(origins[index]) - 0.5) / Float(Self.cell - 1)
        let place = SIMD2(Float(index % grid.x), Float(firstRow + index / grid.x))
        return place
            + simd_clamp(share, .init(repeating: Self.inside.lowerBound), .init(repeating: Self.inside.upperBound))
    }

    private func isInside(_ panel: SIMD4<Float>) -> Bool {
        panel.z > 0 && panel.w > 0 && panel.x >= panel.z && panel.y >= panel.w
            && panel.x + panel.z <= Float(grid.x) && panel.y + panel.w <= Float(grid.y)
    }
}
