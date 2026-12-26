import SHCore
import simd

/// The picture of PAL. `vbSetWorldScreenMatrix` stretches the world upward with `GsIDMATRIX2` before the camera turns to
/// it, so the higher the camera stands over a place, the less of the stretch is left there.
///
/// A place in the picture is in metres from the eye: to the right, up and away. The same length across, upward and at
/// the same distance takes the same number of pixels.
extension CameraView {
    private static let stretch = SIMD3<Float>(1, PALCamera.stretch, 1)

    /// The ways in the world that go one metre to the right, up and away in the picture.
    package var pictureRight: SIMD3<Float> { right / Self.stretch }
    package var pictureUp: SIMD3<Float> { up / Self.stretch }
    package var pictureForward: SIMD3<Float> { forward / Self.stretch }

    /// Where a point of the world is in the picture.
    package func place(of point: SIMD3<Float>) -> SIMD3<Float> { turn(point - eye) }

    /// How far away the picture shows a point, `SZ` of the GTE in metres.
    package func depth(of point: SIMD3<Float>) -> Float { place(of: point).z }

    /// A way in the world as it goes in the picture.
    package func turn(_ way: SIMD3<Float>) -> SIMD3<Float> {
        let stretched = way * Self.stretch
        return [simd_dot(stretched, right), simd_dot(stretched, up), simd_dot(stretched, forward)]
    }

    /// The point of the world at a place in the picture.
    package func point(at place: SIMD3<Float>) -> SIMD3<Float> {
        eye + pictureRight * place.x + pictureUp * place.y + pictureForward * place.z
    }
}
