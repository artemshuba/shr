import SHCore
import simd
import Testing
@testable import SH1Game

// Sfx_WithFlagsPlay with half volume: full level up to 6 m from Harry, then half of it for every 4 m.
// Entries 1354 and 1355 start from 127 − 20, and entry 1356 from 127.
@Test func storySoundsFadeWithTheDistance() {
    let player = SIMD3<Float>(0, 0, 0)
    let camera = CameraPose(position: [0, 0, 2.5], yaw: 0, pitch: 0)
    func mix(_ distance: Float, trim: Int = CombatMix.storyTrim) -> CombatMix {
        CombatMix(storySoundAt: [0, 0, -distance], trim: trim, player: player, camera: camera)
    }

    #expect(mix(6).left == 107 - 107 * 127 / 255 && mix(6).left == mix(6).right)
    #expect(mix(10).left == 107 - 107 * 191 / 255 && mix(14).left == 107 - 107 * 223 / 255)
    #expect(mix(6, trim: 0).left == 127 - 127 * 127 / 255)
    #expect(mix(60).left == 0)

    // A sound on the right is quieter on the left.
    let side = CombatMix(storySoundAt: [5, 0, 0], player: player, camera: camera)
    #expect(side.left < side.right)
}
