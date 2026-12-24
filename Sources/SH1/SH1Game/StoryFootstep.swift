import SHCore
import SH1Assets
import simd

/// One footstep of the story, mixed for the place where the foot lands.
package struct StoryFootstep: Sendable, Equatable {
    package enum Walker: Sendable, Equatable {
        case harry(CombatCue), cheryl, cybil(CombatCue)

        /// EUR g_Vab_InfoTable.volumeMin. Cheryl's step is entry 1353.
        fileprivate var trim: Int {
            switch self {
            case .harry(let cue), .cybil(let cue): CombatSound.Sample.cue(cue).trim
            case .cheryl: -60
            }
        }
    }

    /// Q8(0.5), Cheryl's volume while a scene has control.
    static let sceneVolume = 128
    /// Cheryl_DistantFootstepSfxPlay puts the source this far from Harry, in metres.
    static let distantRange: Float = 16
    /// The quietest distant step in Q8. The others are up to 31 louder.
    static let distantVolume = 75

    package let walker: Walker
    package let mix: CombatMix

    init(
        _ walker: Walker, at position: SIMD3<Float>, volume: Int, pitch: Int?, player: SIMD3<Float>,
        camera: CameraPose
    ) {
        self.walker = walker
        mix = CombatMix(
            source: position, volume: volume, pitch: pitch, trim: walker.trim, player: player, camera: camera)
    }

    /// Cheryl_FootstepSfxPlay fades her steps by the squared Q8 distance on the ground. They keep one
    /// volume up to 7.8 m and are silent from 13.5 m. The mix attenuates the result once more.
    static func chaseVolume(from cheryl: SIMD3<Float>, to harry: SIMD3<Float>) -> Int {
        let near = 2000 * 2000, silent = 12_000_000
        let x = GroanerMovement.q(cheryl.x - harry.x) >> 4
        let z = GroanerMovement.q(cheryl.z - harry.z) >> 4
        let distance = min(silent, max(near, x * x + z * z))
        return (silent - distance) >> 16
    }
}
