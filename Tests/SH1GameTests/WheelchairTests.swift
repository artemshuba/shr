import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The wheelchair of Map_WorldObjectsUpdate in MAP0_S00.
struct WheelchairTests {
    private static let near = SIMD2<Float>(-266, -246)
    private static let camera = CameraPose(position: [-264, 1.5, -246], yaw: -.pi / 2, pitch: 0)

    @Test func wheelTurnsOnlyInItsSectors() {
        var chair = Wheelchair()
        chair.update(raw: 4096, player: [-120, -240])
        #expect(!chair.isPresent && !chair.hasStarted && chair.mix(player: .zero, camera: Self.camera) == nil)

        let still = chair.rotation
        chair.update(raw: 34, player: Self.near)
        #expect(chair.isPresent && chair.hasStarted && chair.rotation != still)

        // The sound of the street does not come back.
        chair.update(raw: 34, player: [-120, -240])
        #expect(!chair.isPresent && chair.hasStarted)
    }

    @Test func wheelMakesAQuarterToAThirdOfATurnPerSecond() {
        var chair = Wheelchair()
        chair.update(raw: 0, player: Self.near)
        var last = chair.rotation, turned: Float = 0
        for _ in 0..<120 {
            chair.update(raw: 34, player: Self.near)
            // Around its own axle, whatever way it lies.
            let step = last.inverse * chair.rotation
            #expect(simd_length(SIMD2(step.imag.x, step.imag.y)) < 0.001)
            turned += abs(2 * asin(step.imag.z))
            last = chair.rotation
        }
        #expect((Float.pi / 2...Float.pi * 3 / 4).contains(turned))
    }

    /// Sfx_WithFalloffAndPitchPlay at Q8(0.25) and 8 m: a quarter of 127 at the wheel, nothing from 8 m on.
    @Test func wheelFadesWithTheDistance() throws {
        var chair = Wheelchair()
        chair.update(raw: 34, player: Self.near)
        func mix(_ distance: Float) -> CombatMix? {
            chair.mix(player: Wheelchair.position + [distance, 0, 0], camera: Self.camera)
        }

        let levels = try [Float(0), 4, 8, 20].map { distance in
            let mix = try #require(mix(distance))
            return max(mix.left, mix.right)
        }
        #expect(levels[0] == 127 - 127 * 191 / 255 && levels[1] == 127 - 127 * 223 / 255)
        #expect(levels[2] == 0 && levels[3] == 0)
    }

    @Test(.needsDisc) func wheelIsASeparatePartOfTheMap() throws {
        let map = try TestDisc.library().map(.opening)
        let prop = try #require(map.props.first)
        #expect(map.props.count == 1 && prop.kind == .wheel)
        let corners = prop.batches.flatMap { $0.corners + $0.overlays }
        #expect(corners.count == 288)
        // A flat ring around its axle, which is Z.
        #expect(corners.allSatisfy { simd_length(SIMD2($0.position.x, $0.position.y)) < 0.4 })
        #expect(corners.allSatisfy { abs($0.position.z) < 0.1 })

        let track = try #require(map.opening)
        #expect(track.wheel.gain > 0 && !track.wheel.samples.isEmpty)
    }
}
