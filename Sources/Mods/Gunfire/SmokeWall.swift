import SH1Rendering
import simd

/// A surface in the way of smoke.
struct SmokeWall {
    /// Where the middle of a puff stops, some way in front of the surface.
    let point: SIMD3<Float>
    /// Toward the smoke.
    let normal: SIMD3<Float>

    /// Looks for the first surface.
    /// - Parameters:
    ///   - way: A unit vector.
    ///   - reach: How far the middle of the puff would go, in metres.
    ///   - clearance: Metres between that middle and the surface.
    init?(
        ahead way: SIMD3<Float>, from start: SIMD3<Float>, reach: Float, clearance: Float, in street: StreetRay
    ) {
        guard let hit = street.first(from: start, along: way * (reach + clearance)) else { return nil }

        normal = hit.normal
        // A puff that starts closer than that stays where it is.
        point = start + way * max(0, simd_distance(start, hit.point) - clearance)
    }
}
