import SH1Assets
import SHCore
import simd

/// The part of the map that a demo has loaded: Demo_ActiveChunkProximityCheck. Enemies outside it do not appear.
///
/// The disc set the pace of loading, so the recordings left everything alone that could still be on its way.
struct DemoReach {
    /// How far ahead of the camera the streets load, in metres, and the most of it along one axis.
    private static let sight: Float = 9, sightPerAxis: Float = 6
    /// From this far off Harry, a camera counts as one at ``cameraReach`` metres from him.
    private static let farCamera: Float = 16, cameraReach: Float = 14
    /// A sector of the streets counts within this distance, in metres.
    private static let margin: Float = 4.5

    /// The point that loading goes by: WorldGfx_CloseRangeChunksInit.
    private let middle: SIMD2<Float>
    /// The sector of a room. Nil in the streets.
    private let room: SIMD2<Int>?

    init(harry: SIMD2<Float>, camera: CameraPose, isInterior: Bool) {
        let ahead = SIMD2(sin(camera.yaw), -cos(camera.yaw))
        let limit = SIMD2(repeating: Self.sightPerAxis)
        let point =
            SIMD2(camera.position.x, camera.position.z)
            + simd_clamp(ahead * Self.sight * cos(camera.pitch), -limit, limit)

        middle = simd_distance(point, harry) > Self.farCamera ? harry + ahead * Self.cameraReach : point
        room = isInterior ? MapArea.sector(at: harry) : nil
    }

    func contains(_ point: SIMD2<Float>) -> Bool {
        let sector = MapArea.sector(at: point)
        if let room { return sector == room }

        // Sectors count along Z of the original, which is the other way round.
        let corner = SIMD2(Float(sector.x), Float(-sector.y - 1)) * MapArea.sectorSize
        let nearest = simd_clamp(middle, corner, corner + MapArea.sectorSize)
        return simd_distance(middle, nearest) <= Self.margin
    }
}
