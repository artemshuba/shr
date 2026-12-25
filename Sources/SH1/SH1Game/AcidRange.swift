import SHCore
import SH1Assets

/// What a stream of acid can run into, and the light and the picture that it is in.
struct AcidRange {
    /// The whole texture, in 1/128.
    private static let daylight = 128

    let collision: TownCollision
    let harry: BodyVolume
    let camera: CameraView
    /// Nil where the light of the map does not reach the effects.
    let light: LampLevel?

    func light(at point: SIMD3<Int>) -> Int { light?.level(at: point) ?? Self.daylight }

    func floor(at point: SIMD2<Int>) -> Int { collision.bloodSurface(point).height }

    /// Ray_GeomAndCharaTraceGet
    func first(from point: SIMD3<Int>, along way: SIMD3<Int>) -> AcidStream.Obstacle? {
        let trace = CombatTrace(bodies: [harry], collision: collision)
        guard let hit = trace.contact(from: point.rendered, along: way.rendered) else { return nil }
        guard case .actor = hit.object else { return .other }

        return .harry(hit.point)
    }
}
