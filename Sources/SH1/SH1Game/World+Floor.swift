import SH1Assets
import SHCore
import simd

/// The dust and the marks on the floor of the mall while the functions of the map move the larva. ``Twinfeeler`` has them
/// during the fight.
extension World {
    mutating func breakFloor(_ request: ProgramRequest) {
        guard let assets = combatAssets?.twinfeeler else { return }

        let larva = stagedLarva, raw = paced(visit?.frame ?? 0), collision = collision
        encounter?.scene.affect { field in
            var ground = field.effects.ground ?? TwinfeelerGround()
            switch request {
            case .dust(let place): ground.raise(at: CombatSpace.native(place))
            case .dig(let isUp, let place):
                let point = CombatSpace.native(place)
                ground.start(
                    TwinfeelerDig(way: isUp ? .up : .down, point: point),
                    floor: collision.bloodSurface([point.x, point.z]).height)
            case .stirFloor(let isUnderground):
                guard let larva, raw > 0 else { return }

                let joints = larva.figure.bones.map { SIMD3<Int>(($0.position * 4096).rounded(.towardZero)) }
                ground.advance(
                    raw, joint: { joints[$0] }, yaw: larva.yaw, isUnderground: isUnderground, assets: assets,
                    random: &field.random)
            default: ground = TwinfeelerGround()
            }
            field.effects.ground = ground
        }
    }

    /// The original draws the marks together with the larva, so they go when it does.
    mutating func leaveFloor() {
        guard encounter?.scene.effects.ground != nil, stagedLarva == nil,
            encounter?.scene.enemies.contains(where: { $0 is Twinfeeler }) == false
        else { return }

        encounter?.scene.affect { $0.effects.ground = nil }
    }

    private var stagedLarva: (figure: StoryFigure, yaw: Int)? {
        let kind = StagedEnemy.twinfeeler.rawValue
        guard let visit, let actor = visit.program.actors.first(where: { $0.character == kind }),
            let model = visit.story.actor(kind)
        else { return nil }

        return (StoryFigure(actor, model: model), actor.yaw)
    }
}
