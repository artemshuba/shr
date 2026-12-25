import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// What the functions of MAP7_S03 draw themselves, from the scene with Dahlia to the escape. When each effect shows
/// follows from the steps of the scenes in the decompilation.
@Suite(.needsDisc)
struct LastRoomEffectsTests {
    private static let bottle = 391, cybil = 449
    /// The scene with Dahlia is over.
    private static let fightBegins = 577
    /// Chara_EndingDahlia
    private static let dahlia = 31

    private enum Effect: String, CaseIterable {
        case halo, bolts, burningBody, fire, stars, snow, afterimage, blood, beam, splash, embers
    }

    /// Which effects the story has shown.
    private struct Record {
        private(set) var effects = Set<Effect>()
        /// The most flames that have burned on the bones of Dahlia at once.
        private(set) var boneFlames = 0
        private(set) var failures = 0

        mutating func add(_ world: World) {
            guard let program = world.visit?.program, let combat = world.combat else { return }

            let shown = program.effects, onBones = shown.pictures.count { $0.slot >= LastRoomReader.firstBoneSlot }
            failures = program.failures
            boneFlames = max(boneFlames, onBones)
            add(.halo, !combat.halo.isEmpty)
            add(.bolts, world.inCutscene && combat.lightning?.pieces.isEmpty == false)
            add(.burningBody, onBones > 0)
            add(.fire, combat.lightning?.flames.isEmpty == false)
            add(.stars, combat.lightning?.stars.isEmpty == false)
            add(.snow, !world.snowflakes.isEmpty)
            add(.afterimage, world.afterimage == .blends)
            add(.blood, world.inCutscene && !combat.effects.sprites.isEmpty)
            for wave in combat.lightning?.waves ?? [] where world.inCutscene && wave.grid.contains(where: { $0 > 0 }) {
                switch wave.look {
                case .beam: add(.beam, true)
                case .splash: add(.splash, true)
                case .embers: add(.embers, true)
                case .ring: break
                }
            }
        }

        private mutating func add(_ effect: Effect, _ isShown: Bool) {
            if isShown { effects.insert(effect) }
        }
    }

    /// Cybil comes only if she lives, the child bleeds only if Kaufmann throws the bottle, and only then does Harry
    /// carry the baby out into the snow.
    @Test(arguments: [[bottle, cybil], [bottle], [cybil], []] as [Set<Int>])
    func everySceneShowsItsEffects(flags: Set<Int>) throws {
        var walker = try StoryWalker(.nowhere, at: [139.7, 101.1], flags: flags)
        var before = Record(), after = Record()
        #expect(
            walker.play(for: 400) {
                before.add($0.world)
                return $0.flags.contains(Self.fightBegins)
            })
        #expect(
            walker.play(for: 1200, fights: true) {
                after.add($0.world)
                return $0.world.resultsScreen != nil
            })

        let hasBottle = flags.contains(Self.bottle), hasCybil = flags.contains(Self.cybil)
        var first: Set<Effect> = [.halo, .bolts, .burningBody]
        if hasCybil { first.formUnion([.beam, .afterimage]) }
        if hasBottle { first.formUnion([.splash, .blood]) }
        var last: Set<Effect> = [.halo, .fire]
        if hasCybil || hasBottle { last.insert(.embers) }
        if hasBottle { last.formUnion([.stars, .snow]) }
        #expect(before.effects == first, "\(before.effects.map(\.rawValue))")
        #expect(after.effects == last, "\(after.effects.map(\.rawValue))")
        // func_800DB288 lights every bone but the root.
        #expect(before.boneFlames == 17)
        #expect(before.failures == 0 && after.failures == 0)
    }

    /// Every flame burns on a bone of the body, wherever it falls.
    @Test func theFlamesFollowTheBody() throws {
        var walker = try StoryWalker(.nowhere, at: [139.7, 101.1])
        var farthest: Float = 0, pictures = 0
        walker.play(for: 400) { walker in
            let world = walker.world
            guard let visit = world.visit, !visit.program.effects.pictures.isEmpty,
                let body = visit.program.actors.first(where: { $0.character == Self.dahlia }),
                let model = visit.story.actor(Self.dahlia)
            else { return walker.flags.contains(Self.fightBegins) }

            let bones = StoryFigure(body, model: model).bones.map { $0.position * [1, -1, -1] }
            pictures += 1
            for flame in visit.program.effects.pictures where flame.slot >= LastRoomReader.firstBoneSlot {
                let place = CombatSpace.world(flame.position)
                farthest = max(farthest, bones.map { simd_distance($0, place) }.min() ?? .infinity)
            }
            return false
        }
        // The body has moved on by a picture.
        #expect(pictures > 100 && farthest < 0.15, "\(pictures) \(farthest)")
    }
}
