import SHCore
import SH1Assets
import Foundation
import simd

/// PAL uses 320 pixels and 255 progressive lines with a 240-unit projection distance.
/// The framing guard uses half the angle to a full screen, unlike the lens.
package enum PALCamera {
    static let projection: Float = 240
    static let width: Float = 320
    static let height: Float = 255
    /// GsIDMATRIX2 stretches the world upward, so that the lines of PAL fill a screen of 4 by 3.
    package static let stretch = ProgramView.stretch
    /// The height of the whole picture in pixels, if they were as high as they are wide.
    package static let squareLines = height / stretch
    package static var lines: Float { height }

    /// What is closer than 4 units of Q8 has no place on the screen.
    private static let nearest: Float = 4.0 / 256
    /// The check looks two pixels beyond each side.
    private static let margin: Float = 2

    /// What the divider of the GTE yields for a point too close to it, and where the edges of its screen are.
    private static let mostScale: Float = 131071.0 / 65536, screen: ClosedRange<Float> = -1024...1023

    static func fov(projection: Float = projection) -> Float {
        2 * atan(0.5 * squareLines / projection) * 180 / .pi
    }

    /// The width of a pixel at a distance of one metre, in metres.
    package static func pixel(fov: Float) -> Float { 2 * tan(fov * .pi / 360) / squareLines }

    /// Whether the GTE can divide by the distance of a point, which half the projection distance is too little for.
    static func isAhead(_ point: SIMD3<Float>, of camera: CameraPose) -> Bool {
        let view = CameraView(camera)
        return view.depth(of: point) > projection / 2 / 256
    }

    /// RotTransPers. The pixel of a point from the middle of the screen, to the right and down.
    ///
    /// - Parameter projection: The distance of the screen in a scene, vcChangeProjectionValue.
    static func project(
        _ point: SIMD3<Float>, from camera: CameraPose, projection: Float = projection
    ) -> SIMD2<Int> {
        let place = CameraView(camera).place(of: point), depth = place.z * 256
        let scale = depth > projection / 2 ? projection / depth : mostScale
        let pixel = SIMD2(place.x, -place.y) * 256 * scale
        return SIMD2(Int(clamp(pixel.x).rounded(.down)), Int(clamp(pixel.y).rounded(.down)))
    }

    private static func clamp(_ value: Float) -> Float { min(screen.upperBound, max(screen.lowerBound, value)) }

    /// Vw_AabbVisibleInScreenCheck. Whether the corners of a box in front of the camera span any of the screen.
    ///
    /// - Parameters:
    ///   - low: One corner of the box, native Q12.
    ///   - high: The opposite one.
    static func shows(_ low: SIMD3<Int>, _ high: SIMD3<Int>, from camera: CameraPose) -> Bool {
        let view = CameraView(camera)
        var least = SIMD2<Float>(repeating: .infinity), most = -least
        for corner in 0..<8 {
            let point = SIMD3(
                corner & 1 == 0 ? low.x : high.x, corner & 2 == 0 ? low.y : high.y, corner & 4 == 0 ? low.z : high.z)
            let seen = view.place(of: CombatSpace.world(point))
            guard seen.z >= nearest else { continue }

            let place = SIMD2(seen.x, seen.y) * projection / seen.z
            least = simd_min(least, place)
            most = simd_max(most, place)
        }

        let edge = SIMD2(width / 2, (height / 2).rounded(.down)) + margin
        return all(most .>= -edge) && all(least .<= edge)
    }
}

/// Screen_CutsceneCameraStateUpdate drives the automatic camera from
/// the border fade. OPEN.DMS has its own projection and bypasses this lens.
struct EventLens: Sendable {
    private(set) var shade: Double = 0
    private(set) var bottomOffset: Float = 0
    /// Whether the black bars are there to stay. False as soon as they begin to fade out.
    private(set) var isFramed = false

    // CutsceneActive suppresses the event zoom during OPEN's border exit.
    private var openingShade: Int?
    mutating func returnFromOpening() {
        openingShade = 4095
        shade = 1
        bottomOffset = 0.5
    }

    // 240 + ((377 - 240) * 4095 >> 12) = 376 at full shade.
    // Interpolate between endpoints to avoid stepping the zoom at 120 Hz.
    private static let closeProjection: Float = 376
    private func blendedProjection(from base: Float) -> Float {
        openingShade != nil ? base : base + Float(shade) * (Self.closeProjection - base)
    }
    var projection: Float { blendedProjection(from: PALCamera.projection) }
    var guardAngles: SIMD2<Float> {
        SIMD2(atan2(320, projection), atan2(PALCamera.height, projection)) / 2
    }

    /// CutsceneBorder_ForceShow. The black bars are there at once.
    mutating func showBorders() {
        openingShade = nil
        shade = 1
        bottomOffset = 0.5
        isFramed = true
    }

    mutating func advance(active: Bool, seconds: Double, effective: Int? = nil) {
        isFramed = active
        // vcSetEvCamRate receives the shade before this tick's update.
        bottomOffset = Float(shade) * 0.5
        if let openingShade, !active {
            let next = max(0, openingShade - (effective ?? Int(seconds * 4096)))
            self.openingShade = next == 0 ? nil : next
            shade = Double(next) / 4095
            return
        }
        openingShade = nil
        let next = shade + (active ? seconds : -seconds)
        // Avoid keeping a nearly invisible overlay alive for an extra frame.
        if next < 1e-10 { shade = 0 } else if next > 1 - 1e-10 { shade = 1 } else { shade = next }
    }

    /// The bars as the functions of a map set them: g_SysWork.cutsceneBorderState.
    var bars: ProgramState.Bars {
        if isFramed { return shade == 1 ? .shown : .appear }
        return shade > 0 ? .leave : .hidden
    }

    /// Bars that a scene shows, or lets go of, are there in full at once.
    mutating func jump(to bars: ProgramState.Bars) {
        guard bars == .shown || bars == .leave else { return }

        shade = 1
        // The world may stand still, and then nothing else tells that they are there to stay.
        isFramed = bars == .shown
    }

    func fov(gameplay: Float) -> Float {
        guard openingShade == nil, shade > 0 else { return gameplay }
        if shade == 1 { return PALCamera.fov(projection: Self.closeProjection) }
        let base = 1 / PALCamera.pixel(fov: gameplay)
        return PALCamera.fov(projection: blendedProjection(from: base))
    }
}
