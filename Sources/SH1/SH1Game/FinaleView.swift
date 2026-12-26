import SHCore

/// What one of the last bosses sees on one update. Native axes, Q12 unless noted.
struct FinaleView {
    struct Harry {
        let position: SIMD3<Int>
        /// The joint of his chest, Q8.
        let chest: SIMD3<Int>
        let isDead: Bool
    }

    let step: CombatStep
    let harry: Harry
    let difficulty: CombatDifficulty
    /// `Inventory_GunsAvailableCheck`. Whether he has any rounds left.
    let hasRounds: Bool
    /// Whether a point is in front of the camera, Q8.
    let isAhead: (SIMD3<Int>) -> Bool
    /// RotTransPers. Where a point of the wave is on the screen, in pixels from its middle. The point is on a plane
    /// that stands at a place with a yaw. Both are Q8.
    let project: (_ point: SIMD2<Int>, _ place: SIMD3<Int>, _ yaw: Int) -> SIMD2<Int>

    /// Whether the original would run a frame now.
    var poll: Bool { step.control > 0 }
}

extension FinaleView {
    /// What a boss of the last room sees in a fight.
    init(_ turn: EnemyTurn, of harry: PlayerInjury, camera: CameraPose) {
        let place = CombatSpace.native(turn.player.position)
        self.init(
            step: turn.step,
            harry: .init(position: place, chest: turn.frame.chest ?? place &>> 4, isDead: harry.dead),
            difficulty: turn.frame.difficulty, hasRounds: turn.frame.hasRounds,
            isAhead: { PALCamera.isAhead(Self.world($0), of: camera) },
            project: { point, place, yaw in
                let across = SIMD3(
                    (point.x * CombatAngles.sine(yaw + 1024)) >> 12, point.y,
                    -((point.x * CombatAngles.sine(yaw)) >> 12))
                return PALCamera.project(Self.world(place &+ across), from: camera)
            })
    }

    /// - Parameter point: Native Q8.
    private static func world(_ point: SIMD3<Int>) -> SIMD3<Float> { CombatSpace.world(point &<< 4) }
}
