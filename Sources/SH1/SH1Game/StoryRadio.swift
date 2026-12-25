import SH1Assets
import SHCore
import simd

/// The noise of the radio near enemies: the end of Game_NpcUpdate.
///
/// Two loops play at once. Each of them stays with the enemy that it has found for as long as that is among the
/// closest ones.
struct StoryRadio: Sendable {
    /// An enemy that the radio can hear.
    struct Source {
        let slot: Int
        let position: SIMD3<Float>
        /// To Harry over the ground, in metres.
        let distance: Float
    }

    private struct Voice {
        let cue: StorySounds.Cue
        var slot: Int?
        /// Whether the loop has just begun. Its volume follows the distance only from the next picture on.
        var isNew = false
        var position = SIMD3<Float>.zero
        /// Q8.
        var attenuation = 0
    }

    /// How far it hears, in metres.
    private static let range: Float = 32
    /// How many of the closest enemies count.
    private static let mostSources = 3
    /// The attenuation of a metre, Q8. It is half of that in the streets.
    private static let attenuationPerMetre: Float = 16

    private var voices = [Voice(cue: .radioInterference), Voice(cue: .radioStatic)]
    /// Whether an enemy is near, even if the radio is off: g_RadioPitchState.
    private(set) var isDisturbed = false

    /// - Parameters:
    ///   - sources: The living enemies.
    ///   - isOn: Whether Harry has the radio on.
    mutating func update(_ sources: [Source], isOn: Bool, isInterior: Bool) {
        let closest = sources.filter { $0.distance < Self.range }.sorted { $0.distance < $1.distance }
            .prefix(Self.mostSources)
        isDisturbed = !closest.isEmpty
        guard isOn else {
            for index in voices.indices { voices[index].slot = nil }
            return
        }

        let old = voices.map(\.slot)
        for index in voices.indices where !closest.contains(where: { $0.slot == voices[index].slot }) {
            voices[index].slot = nil
        }
        for index in voices.indices where voices[index].slot == nil {
            voices[index].slot = closest.first { source in !voices.contains { $0.slot == source.slot } }?.slot
        }
        for index in voices.indices {
            guard let source = closest.first(where: { $0.slot == voices[index].slot }) else { continue }

            // The original rounds the square down.
            let distance = (source.distance * source.distance).rounded(.down).squareRoot()
            let steps = Int(distance * Self.attenuationPerMetre)
            voices[index].isNew = old[index] == nil
            voices[index].position = source.position
            voices[index].attenuation = min(255, isInterior ? steps : steps / 2)
        }
    }

    /// The loops that are on.
    func sounds(heardFrom camera: CameraPose) -> [StorySound] {
        voices.filter { $0.slot != nil }.map { voice in
            let mix =
                voice.isNew
                ? CombatMix(attenuation: 0, trim: voice.cue.trim)
                : CombatMix(
                    attenuation: voice.attenuation, balance: CombatMix.pan(voice.position, camera), trim: voice.cue.trim
                )
            return StorySound(cue: voice.cue, mix: mix)
        }
    }
}
