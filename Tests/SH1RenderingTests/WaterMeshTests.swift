import AtomicBase
import CoreGraphics
import SH1Assets
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

/// shLensFlareExec: the water of the sewer shows only in the light of the flashlight, and its waves move.
@Test(.needsDisc, .needsMetal)
@MainActor func waterShowsInTheLight() async throws {
    let pool = try Pool(try #require(try TestDisc.map(Location(MapName(5, 0))).water))
    let lamp = SIMD3<Float>(-92, 1, -7)

    // Nothing but the background without the lamp and where the lamp has no water.
    let dark = try await pool.picture(lamp: nil, time: 0)
    #expect(Set(dark).count == 1)
    #expect(try await pool.picture(lamp: [-125, 1, -7], time: 0) == dark)

    let lit = try await pool.picture(lamp: lamp, time: 0), later = try await pool.picture(lamp: lamp, time: 1)
    let bright = lit.count { $0 > dark[0] }
    #expect(bright > lit.count / 20, "\(bright)")
    #expect(zip(lit, later).contains { abs($0 - $1) > 4 })
    // The waves begin again after 128 pictures of the PAL version.
    #expect(try await pool.picture(lamp: lamp, time: Double(WaterSheet.steps) / 25) == lit)
}

@MainActor private struct Pool {
    private static let fov: Float = 50, side = 96
    private static let camera = CameraPose(position: [-92, 2, -3], yaw: 0, pitch: 0.4)

    private let output: RenderStage
    private let water: WaterMesh

    init(_ water: MapWater) throws {
        output = try RenderStage { _ in }
        try StormMesh.register(on: try #require(output.runtime.renderer as? MetalRenderer))
        self.water = WaterMesh(parent: output.scene.root, water: water, origin: .zero)
        output.scene.environment.background = .color(.zero)
    }

    /// The brightness of each pixel, 0 to 255.
    func picture(lamp: SIMD3<Float>?, time: Double) async throws -> [Int] {
        let lamp = lamp.map { NightStreet.Lamp(position: $0, direction: simd_normalize([0, -0.3, -1])) }
        water.update(lamp: lamp, view: CameraView(Self.camera), fov: Self.fov, time: time, brightness: 0)
        output.present(camera: Self.camera, origin: .zero, fov: Self.fov)

        let size = CGSize(width: Self.side, height: Self.side)
        let bytes = try #require(await output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
        return stride(from: 0, to: bytes.count, by: 4).map { start in
            bytes[start..<start + 3].reduce(0) { $0 + Int($1) } / 3
        }
    }
}
