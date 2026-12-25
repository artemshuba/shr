/// What Cybil sees on one update. Native Q12 axes.
struct MonsterCybilView {
    /// What a line from her pistol meets first.
    enum Obstacle: Equatable {
        case wall
        case harry(at: SIMD3<Int>)
    }

    struct Harry {
        /// How he takes the shot that has thrown him over.
        enum Fall { case flies, lies, rises }

        /// Her hands around his neck.
        struct Grip {
            /// Nil once he has got away.
            let side: PlayerPin.Side?
            /// The keys of his own animation, Q12. They stay as they were for a moment.
            let time: Int
        }

        let position: SIMD3<Int>
        /// How far his middle is from his feet, collision.box.offsetY.
        let middle: Int
        /// Q12 metres a second.
        let speed: Int
        /// attackReceived is set: some attack still has him.
        let isStruck: Bool
        /// CharaFlag_Unk4. For a while nothing new can reach him.
        let isProtected: Bool
        let isDead: Bool
        let fall: Fall?
        let grip: Grip?
    }

    let step: CombatStep
    let harry: Harry
    /// Whether Harry sees nothing but what the flashlight shows, and whether he has a target. Both change her aim.
    let isDark, isAimedAt: Bool
    /// Vw_AabbVisibleInScreenCheck. Whether any of the box shows on the screen.
    let isOnScreen: (_ low: SIMD3<Int>, _ high: SIMD3<Int>) -> Bool
    /// Collision_WallDetect. What is left of a way after everything that is in it.
    let move: (_ body: ActorCylinder, _ from: SIMD3<Int>, _ way: SIMD3<Int>) -> SIMD3<Int>
    /// Ray_GeomAndCharaTraceGet
    let trace: (_ from: SIMD3<Int>, _ way: SIMD3<Int>) -> Obstacle?
    /// Ray_GeomTraceGet, for the walls alone.
    let isBlocked: (_ from: SIMD3<Int>, _ way: SIMD3<Int>) -> Bool
    /// Where one of her strikes from her hand, along her yaw, meets him, and how it shoves him. Nothing may be between
    /// him and her eyes.
    let strike: (_ attack: MeleeSweep.Attack, _ hand: SIMD3<Int>, _ yaw: Int, _ eyes: SIMD3<Int>) -> MeleeSweep.Impact?

    /// Whether the original would run a frame now.
    var poll: Bool { step.control > 0 }
}
