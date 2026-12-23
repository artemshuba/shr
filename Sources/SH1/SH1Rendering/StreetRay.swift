import Foundation
import SH1Assets
import simd

/// Finds the visible surface along a ray. The PS1 collision shapes are too coarse for that: marks placed on them
/// would hang in the air beside poles and cars.
package struct StreetRay {
    package struct Hit {
        package let point: SIMD3<Float>
        /// Square to the triangle, toward the shooter.
        package let normal: SIMD3<Float>
        package let surface: MapSurface
        /// The mean texture color around the point, as stored on the disc.
        package let color: SIMD3<Float>
    }

    private struct Triangle {
        let corner, edge1, edge2: SIMD3<Float>
        let uv, uv1, uv2: SIMD2<Float>
        let batch: Int
        let surface: MapSurface
    }

    /// Metres. The longest shot crosses about four cells.
    private static let cellSize: Float = 4
    /// Texels on each side of the point that make up its color.
    private static let colorReach = 3

    private let atlases: [Atlas]
    private var triangles = [Triangle]()
    private var cells = [SIMD2<Int>: [Int]]()

    package init(_ batches: [MapScene.Batch]) {
        atlases = batches.map(\.atlas)
        for (index, batch) in batches.enumerated() {
            add(batch.corners, surfaces: batch.surfaces, batch: index)
            add(batch.overlays, surfaces: batch.overlaySurfaces, batch: index)
        }
    }

    package func first(from origin: SIMD3<Float>, along delta: SIMD3<Float>) -> Hit? {
        var nearest: Float = 1
        var found: (triangle: Triangle, uv: SIMD2<Float>)?
        for cell in Self.cells(origin, origin + delta) {
            for index in cells[cell] ?? [] {
                let triangle = triangles[index]
                guard let hit = Self.intersect(triangle, from: origin, along: delta), hit.distance < nearest,
                    isOpaque(hit.uv, batch: triangle.batch)
                else { continue }
                nearest = hit.distance
                found = (triangle, hit.uv)
            }
        }
        guard let found else { return nil }

        return Hit(
            point: origin + delta * nearest,
            normal: simd_normalize(simd_cross(found.triangle.edge1, found.triangle.edge2)),
            surface: found.triangle.surface, color: color(found.uv, batch: found.triangle.batch))
    }

    private static func cells(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> [SIMD2<Int>] {
        let low = simd_min(a, b) / cellSize, high = simd_max(a, b) / cellSize
        let columns = Int(floor(low.x))...Int(floor(high.x)), rows = Int(floor(low.z))...Int(floor(high.z))
        return rows.flatMap { z in columns.map { SIMD2($0, z) } }
    }

    /// Möller–Trumbore against the front side.
    private static func intersect(
        _ triangle: Triangle, from origin: SIMD3<Float>, along delta: SIMD3<Float>
    ) -> (distance: Float, uv: SIMD2<Float>)? {
        let p = simd_cross(delta, triangle.edge2)
        let determinant = simd_dot(triangle.edge1, p)
        guard determinant > 1e-9 else { return nil }

        let offset = origin - triangle.corner
        let u = simd_dot(offset, p) / determinant
        guard u >= 0, u <= 1 else { return nil }

        let q = simd_cross(offset, triangle.edge1)
        let v = simd_dot(delta, q) / determinant
        guard v >= 0, u + v <= 1 else { return nil }

        let distance = simd_dot(triangle.edge2, q) / determinant
        guard distance >= 0 else { return nil }

        return (distance, triangle.uv + u * triangle.uv1 + v * triangle.uv2)
    }

    private mutating func add(_ corners: [MapScene.Corner], surfaces: [MapSurface], batch: Int) {
        for (index, surface) in surfaces.enumerated() {
            let a = corners[index * 3], b = corners[index * 3 + 1], c = corners[index * 3 + 2]
            let low = simd_min(a.position, simd_min(b.position, c.position))
            let high = simd_max(a.position, simd_max(b.position, c.position))
            for cell in Self.cells(low, high) { cells[cell, default: []].append(triangles.count) }
            triangles.append(
                Triangle(
                    corner: a.position, edge1: b.position - a.position, edge2: c.position - a.position,
                    uv: a.uv, uv1: b.uv - a.uv, uv2: c.uv - a.uv, batch: batch, surface: surface))
        }
    }

    private func texel(_ uv: SIMD2<Float>, in atlas: Atlas) -> SIMD2<Int> {
        let x = Int(uv.x * Float(atlas.atlasWidth)), y = Int(uv.y * Float(atlas.atlasHeight))
        return [min(max(0, x), atlas.atlasWidth - 1), min(max(0, y), atlas.atlasHeight - 1)]
    }

    /// Bullets pass through the holes of fences and railings.
    private func isOpaque(_ uv: SIMD2<Float>, batch: Int) -> Bool {
        let atlas = atlases[batch], p = texel(uv, in: atlas)
        return atlas.rgba[(p.y * atlas.atlasWidth + p.x) * 4 + 3] != 0
    }

    private func color(_ uv: SIMD2<Float>, batch: Int) -> SIMD3<Float> {
        let atlas = atlases[batch], center = texel(uv, in: atlas)
        // Stay on the page of this palette, whose neighbors show the same picture in other colors.
        let page = SIMD2(center.x / atlas.width * atlas.width, center.y / atlas.height * atlas.height)
        var sum = SIMD3<Float>.zero, count: Float = 0
        for y in max(page.y, center.y - Self.colorReach)...min(page.y + atlas.height - 1, center.y + Self.colorReach) {
            for x in max(page.x, center.x - Self.colorReach)...min(page.x + atlas.width - 1, center.x + Self.colorReach)
            {
                let i = (y * atlas.atlasWidth + x) * 4
                guard atlas.rgba[i + 3] != 0 else { continue }
                sum += SIMD3(Float(atlas.rgba[i]), Float(atlas.rgba[i + 1]), Float(atlas.rgba[i + 2])) / 255
                count += 1
            }
        }
        return sum / max(1, count)
    }
}
