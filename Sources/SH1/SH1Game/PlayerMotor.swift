import SHCore
import SH1Assets

/// Player_LowerBodyUpdate for the opening encounter, with digital or stick input.
/// Speeds and distances are Q12. One turn is 4096 units, native +Y is down.
struct PlayerMotor: Sendable {
    typealias Motion = PlayerLocomotion.Motion

    struct Stance {
        var weapon = Weapon.handgun
        var phase = WeaponPhase.lowered
        var locked = false
        var lowerRow: WeaponTrack.Row?
        var upperLinked = true
        var restart = false
        var follow: WeaponTrack?
        var upperKey: Int?
        /// Custom. See ``ControlAssist/promptGait``.
        var promptGait = false
        /// Custom. Sidesteps stay available with a target, where the original switches targets.
        var strafes = false
        /// The turn that is held. A lock on a target keeps it from turning Harry, but not from ending a slide sideways.
        var holdsTurn = false
        /// Whether the update before has cleared what the polls remember.
        var forgetsInput = false
        var armed: Bool { phase != .lowered && phase != .lowering }
        var ready: Bool {
            phase == .lowered || phase == .aiming || phase == .reload || phase == .firing
        }
        var attacking: Bool { phase.isSwing || phase == .firing }
    }

    private struct Input: Sendable {
        private var up = 0, leftTap = 0, rightTap = 0
        private var leftHeld = false, rightHeld = false
        var forward: Bool { up != 0 }
        var chord: Bool { leftTap != 0 && rightTap != 0 }
        var back = false, run = false
        /// A jump backward takes the button itself, whichever way the options read it.
        var jumps = false
        /// Strength and direction of steering, -64...64.
        var turn = 0
        var side = 0
        /// The direction on this poll, without the forward history.
        private(set) var vertical = 0

        mutating func read(_ controls: Set<Control>, turnStrength: Int, running: Bool, reversesRun: Bool, forgets: Bool)
        {
            // Forward survives two polls. The quick-turn chord remembers each
            // sidestep edge for six polls. A gait link clears both histories.
            if forgets {
                up = 0
                leftTap = 0
                rightTap = 0
            }
            vertical = Int(controls.axis(.forward, .backward))
            up = ((up << 1) & 3) | (vertical > 0 ? 1 : 0)
            back = vertical < 0
            let left = controls.contains(.stepLeft)
            let right = controls.contains(.stepRight)
            leftTap = ((leftTap << 1) & 63) | (left && !leftHeld ? 1 : 0)
            rightTap = ((rightTap << 1) & 63) | (right && !rightHeld ? 1 : 0)
            leftHeld = left
            rightHeld = right
            turn = Int(controls.axis(.right, .left)) * turnStrength
            side = Int(controls.axis(.stepRight, .stepLeft))
            run = running
            jumps = running != reversesRun
        }
    }

    // Player_LowerBodyUpdate scales movement against a nominal Q12 step.
    private static let referenceStep = 136
    private static let longRunDistance = 10 * 4096
    private static let brakingContacts = 5
    private static let brakingSpeed = 12_800
    private static let katanaHoldLungeKey = 587

    private var input = Input()
    /// `extraRetreatTurn`
    private var turnsAlikeBackward = false
    private var pace = StickPace()
    private var starting = false
    private var stopping = false
    private var stopOnRight = false
    private var turnStart = 0
    private var jumpStarted = false
    private(set) var wall = PlayerWall()
    private(set) var legs: PlayerLocomotion
    private(set) var torso: PlayerLocomotion
    private var torsoMotion = Motion.idle
    private(set) var state = Motion.idle
    private(set) var speed = 0
    private(set) var runDistance = 0
    private(set) var headingOffset = 0
    private(set) var yaw = 0
    /// D_800C454C, how far the controls turned Harry on this update. A weapon that turns him replaces it.
    private(set) var steering = 0
    var heading: Int { (yaw + headingOffset) & 4095 }
    private(set) var lift: Int?
    /// Whether the floor is not where Harry lands after a jump back.
    private(set) var missesGround = false
    private(set) var skipFirstContact = false
    private(set) var skipSecondContact = false

    init(standing legs: PlayerLocomotion = PlayerLocomotion(standing: true)) {
        self.legs = legs
        torso = legs
    }

    mutating func resume(from key: Int) {
        let endurance = legs.exhaustion
        let distance = runDistance
        let pace = pace
        self = PlayerMotor()
        self.pace = pace
        runDistance = distance
        legs = PlayerLocomotion(exhaustion: endurance, from: key)
        torso = legs
    }

    // A practice shortcut can equip another item with both masks still
    // using the previous ANM. Keep locomotion and exhaustion, but discard
    // poses that address that bank before selecting the replacement.
    mutating func releaseWeapon() {
        if legs.weaponTrack != nil || legs.key >= WeaponTrack.firstKey {
            legs = PlayerLocomotion(exhaustion: legs.exhaustion, standing: true)
        }
        if torso.weaponTrack != nil || torso.key >= WeaponTrack.firstKey {
            torso = legs
            torsoMotion = legs.motion
        }
    }

    /// Inventory_ExitAnimEquippedItemUpdate, which spares a turn around and a jump back.
    mutating func standStill() {
        let standing = PlayerLocomotion(exhaustion: legs.exhaustion, standing: true)
        self = PlayerMotor(standing: standing)
    }

    /// Something other than the controls turned Harry.
    mutating func face(_ heading: Int) {
        yaw = heading & 4095
    }

    /// Whether Harry turns around or jumps back.
    var isCommitted: Bool { [.quickLeft, .quickRight, .jumpBack].contains(state) }

    var canReady: Bool {
        guard !legs.changingGait else { return false }
        switch state {
        case .idle, .walk, .back, .stepLeft, .stepRight, .turnLeft, .turnRight, .exhausted: return true
        default: return false
        }
    }

    var action: TownPlayer.Action {
        switch state {
        case .idle, .look, .exhausted, .turnLeft, .turnRight:
            return legs.motion == .turnLeft ? .turnLeft : (legs.motion == .turnRight ? .turnRight : .idle)
        case .walk: return .walk
        case .back, .jumpBack: return .back
        case .stepLeft: return .stepLeft
        case .stepRight: return .stepRight
        case .run: return .run
        case .runLeft: return .runLeft
        case .runRight: return .runRight
        case .quickLeft, .quickRight: return .aboutFace
        case .wallLeft, .wallRight, .stopLeft, .stopRight, .stumble, .stumbleLeft, .stumbleRight: return .wallStop
        }
    }

    /// The lower control state changes first. Except for the special
    /// walk/run links, the new animation starts on the next update.
    mutating func update(
        _ step: CombatStep, controls: Set<Control>, stick: PlayerStick = .neutral, running: Bool, stance: Stance,
        habits: WalkingHabits = WalkingHabits(), position: SIMD3<Float>, facing: Int, grounded: Bool, health: Int,
        contacts: Int, collision: TownCollision
    ) {
        let dt = step.delta
        guard dt > 0 else { return }
        yaw = facing & 4095
        lift = nil
        missesGround = false
        skipFirstContact = false
        skipSecondContact = false
        input.read(
            controls, turnStrength: stick.turnStrength, running: running, reversesRun: habits.reversesRun,
            forgets: legs.changingGait || stance.forgetsInput)
        turnsAlikeBackward = habits.reversesRetreat
        pace.stick = stick
        let obstacle = wall.probe(at: position, heading: heading, speed: speed, in: collision)
        if stance.phase.isSwing && stance.weapon.stopsToStrike && state != .idle {
            state = .idle
            starting = false
            stopping = false
        }
        let prior = state
        let key = legs.key
        let brake = 1638 * dt / Self.referenceStep
        let accel = 3072 * dt / Self.referenceStep
        var turnRate = 0
        if starting && state != .idle { legs.select(state, restart: true) }

        var contactStatus: Int?
        switch prior {
        case .idle, .exhausted, .turnLeft, .turnRight, .look:
            turnRate = advanceIdle(
                stance, health: health, obstacle: obstacle, position: position,
                collision: collision, brake: brake, dt: dt)
            if stance.phase == .aiming && stance.lowerRow == nil { contactStatus = WeaponTrack.readyStatus }

        case .walk, .back:
            turnRate = advanceWalk(stance, key: key, obstacle: obstacle, brake: brake)

        case .run:
            advanceRun(
                stance, key: key, obstacle: obstacle, contacts: contacts, grounded: grounded,
                zone: collision.runZones.pace(at: [position.x, position.z]), accel: accel, brake: brake, dt: dt)
            turnRate = 4

        case .stepLeft, .stepRight:
            advanceSidestep(stance, key: key, obstacle: obstacle, brake: brake)
            turnRate = 3

        case .runLeft, .runRight:
            advanceSideRun(
                key: key, obstacle: obstacle, contacts: contacts, grounded: grounded,
                accel: accel, brake: brake)
            turnRate = 4

        case .wallLeft, .wallRight:
            reduce(brake >> 1)
            if !legs.linking && key >= (prior == .wallLeft ? 168 : 158) { state = .idle }
            turnRate = 4

        case .stumble:
            reduce(2 * brake / 3)
            if wall.distance <= 2048 { reduce(4 * brake) }
            if !legs.linking && key == Motion.stumble.track.keys.upperBound { state = .idle }

        case .stopLeft, .stopRight, .stumbleLeft, .stumbleRight:
            let right = state == .stopRight || state == .stumbleRight
            let hit = state == .stumbleLeft || state == .stumbleRight
            if hit {
                reduce(brake >> 2)
                if wall.distance < 1393 { speed = 0 }
            } else {
                reduce(brake >> 1)
                turnRate = 2
            }
            let end = hit ? (right ? 378 : 349) : (right ? 364 : 335)
            if !legs.linking && key >= end { state = .idle }
            headingOffset = state == .idle ? 0 : (right ? 1024 : -1024)

        case .quickLeft, .quickRight:
            advanceQuickTurn(stance, key: key, dt: dt)

        case .jumpBack:
            if key < 245 {
                if !jumpStarted { lift = -8192 }
                jumpStarted = true
                speed = 9216
            } else {
                reduce(2 * brake)
            }
            if !legs.linking && key == 246 {
                missesGround = !grounded
                if grounded {
                    state = .idle
                    lift = 0
                }
            }
            headingOffset = 2048
        }

        // Player_CharaRotate divides by the full strength of 64, then 2520 by 16.
        steering = (turnRate * input.turn * dt) >> 10
        yaw = (yaw + steering) & 4095
        starting = state != prior && !legs.changingGait
        if state != prior {
            jumpStarted = false
            stopping = false
        }
        let soundMotion =
            state == .idle && [.idle, .exhausted, .turnLeft, .turnRight].contains(legs.motion)
            ? legs.motion : state
        legs.advance(
            from: prior, to: soundMotion, delta: dt, health: health, phase: stance.phase, pace: pace,
            contactStatus: contactStatus)
        torso.follow(legs, prior: torsoMotion, delta: dt, health: health, pace: pace)
        torsoMotion = nextTorsoMotion(stance)
    }

    /// Player_UpperBodyStateUpdate without a weapon in the hands. The torso turns at once, while the legs first
    /// finish their link to the idle pose.
    private func nextTorsoMotion(_ stance: Stance) -> Motion {
        guard state == .idle else { return state }
        guard stance.phase == .lowered, input.turn != 0 else { return .idle }

        // A torso that comes from another state stands for one update before it turns.
        let stands = torsoMotion == .idle || torsoMotion.turning
        return stands ? (input.turn > 0 ? .turnRight : .turnLeft) : .idle
    }

    private mutating func advanceIdle(
        _ stance: Stance, health: Int, obstacle: PlayerWall.Obstacle,
        position: SIMD3<Float>, collision: TownCollision, brake: Int, dt: Int
    ) -> Int {
        let enteringFollow = stance.follow != nil && legs.weaponTrack?.row != .follow
        let resting = idle(stance, health: health)
        if stance.weapon == .katana && stance.phase.isSwing {
            // Player_LowerBodyUpdate 6318–6349. A tap and the
            // chained cut lunge on entry. The hold waits for key 587.
            let hold = stance.phase == .heavy
            if hold
                ? (speed == 0 && (stance.upperKey ?? 0) >= Self.katanaHoldLungeKey) : (stance.restart || enteringFollow)
            {
                speed = 5 * 4096
                headingOffset = 0
            }
            reduce(0x444 * dt / Self.referenceStep)
        } else {
            reduce(brake * (stance.armed ? 1 : 2))
        }
        if resting && (speed == 0 || stance.armed) {
            if input.forward {
                state = input.run && !stance.armed && obstacle == .clear ? .run : .walk
            } else if input.back {
                if !(stance.attacking || stance.phase == .reload) || speed == 0 {
                    state = input.jumps && !stance.armed ? .jumpBack : .back
                }
            } else if input.side != 0 && (!stance.locked || stance.strafes) {
                let right = input.side > 0
                let sideWall = wall.probe(
                    at: position, heading: heading + input.side * 1024, speed: speed, in: collision)
                let fast = input.run && !stance.armed && sideWall == .clear
                state = right ? (fast ? .runRight : .stepRight) : (fast ? .runLeft : .stepLeft)
            } else if input.chord && !stance.locked && !stance.attacking && stance.phase != .reload {
                state = input.turn < 0 ? .quickLeft : .quickRight
            }
        }
        if state == .idle && !stance.armed && stance.lowerRow == nil && !legs.linking {
            if input.turn != 0 && (legs.motion == .idle || legs.motion == .exhausted) {
                legs.select(input.turn > 0 ? .turnRight : .turnLeft)
            } else if input.turn == 0 && (legs.motion == .turnLeft || legs.motion == .turnRight) {
                legs.select(.idle)
            }
        }
        var turnRate = stance.attacking || stance.phase == .reload ? 0 : (input.run ? 10 : 7)
        // Player_CharaRotate observes the newly selected state even
        // on the first update, before the backward link begins.
        if state == .back && !turnsAlikeBackward { turnRate = -turnRate }
        if stance.phase == .aiming && !stance.locked && input.turn != 0 {
            let rotation = (turnRate * input.turn * dt) >> 6
            let scaled =
                switch stance.weapon {
                case .knife: (rotation * 0x465) >> 9
                case .katana, .axe, .chainsaw: (rotation * 0x15F9) >> 11
                case .pipe, .hammer: (rotation * 0xD2F) >> 10
                case .handgun, .shotgun, .rifle, .blaster, .drill: -(rotation * 0x87F0) >> 14
                }
            speed = Int(Int16(truncatingIfNeeded: scaled)) * Self.referenceStep / dt
        }
        if speed == 0 || input.turn != 0 || stance.holdsTurn { headingOffset = 0 }
        return turnRate
    }

    private mutating func advanceWalk(_ stance: Stance, key: Int, obstacle: PlayerWall.Obstacle, brake: Int) -> Int {
        let prior = state
        let forward = prior == .walk
        if !(forward ? input.forward : input.back) { stopping = true }
        let coast = stance.armed || stance.phase == .lowering
        if stopping && !coast {
            reduce(2 * brake)
        } else {
            pace.latch(forward: forward)
            approach(pace.speed(in: forward ? .walk : .back), by: key >= 2 ? brake : 0, braking: 2 * brake)
            pace.unlatch(forward: forward, pressed: forward ? input.vertical > 0 : input.vertical < 0)
        }
        let left = forward ? 10 : 56
        let right = forward ? 21 : 66
        let first = key == left || key == left + 1
        let second = key == right || key == right + 1
        if stopping {
            if !coast || first || second { state = .idle }
        } else if !forward {
            if input.jumps && !stance.armed && !coast && (second || key == 46 || key == 47) { state = .jumpBack }
        } else if input.run && !stance.armed {
            if obstacle == .clear && (first || second) {
                state = .run
                legs.select(.run, gaitKey: first ? 36 : 26)
                skipFirstContact = first
            } else if obstacle == .clear && stance.promptGait && !legs.linking && !legs.changingGait {
                state = .run
                legs.select(.run, gaitKey: GaitLink.runKey(fromWalk: key))
                skipFirstContact = GaitLink.walkStride.contains(key)
            }
        }
        if state == prior && input.chord && !stance.locked && !stance.attacking && !legs.changingGait {
            state = input.turn < 0 ? .quickLeft : .quickRight
        }
        var turnRate = (forward || stance.locked) ? 5 : 4
        if state == .back && !turnsAlikeBackward { turnRate = -turnRate }
        headingOffset = forward ? 0 : 2048
        return turnRate
    }

    private mutating func advanceRun(
        _ stance: Stance, key: Int, obstacle: PlayerWall.Obstacle, contacts: Int, grounded: Bool,
        zone: RunZones.Pace, accel: Int, brake: Int, dt: Int
    ) {
        pace.latch(forward: true)
        approach(pace.runSpeed(zone, key: key), by: speed < 14336 ? accel : dt >> 2, braking: brake)
        pace.unlatch(forward: true, pressed: input.vertical > 0)
        if grounded { lift = Motion.run.hop(at: key) }
        if legs.status == Motion.run.activeStatus {
            if stance.promptGait && obstacle == .clear && !input.run && input.forward {
                state = .walk
                legs.select(.walk, gaitKey: GaitLink.walkKey(fromRun: key))
                skipSecondContact = GaitLink.runStride.contains(key)
            } else if obstacle != .clear && runDistance >= Self.longRunDistance {
                state = obstacle == .high ? .stumble : (stopOnRight ? .wallRight : .wallLeft)
            } else if obstacle != .clear || !input.run || !input.forward {
                if obstacle == .clear && !input.forward && contacts >= Self.brakingContacts
                    && speed >= Self.brakingSpeed
                {
                    if key == 33 || key == 34 || key == 43 || key == 44 {
                        stopOnRight = key >= 43
                        state = stopOnRight ? .wallRight : .wallLeft
                    }
                } else if key == 30 || key == 31 || key == 41 || key == 42 {
                    state = .walk
                    legs.select(.walk, gaitKey: key < 40 ? 8 : 20)
                }
            }
        }
        headingOffset = 0
    }

    private mutating func advanceSidestep(_ stance: Stance, key: Int, obstacle: PlayerWall.Obstacle, brake: Int) {
        let right = state == .stepRight
        let direction = right ? 1 : -1
        let elapsedKeys = key - (right ? 100 : 75)
        let maximumSpeed = 5120
        if speed > maximumSpeed {
            speed = max(maximumSpeed, speed - brake)
        } else {
            let change = elapsedKeys < 0 ? 0 : (elapsedKeys < 12 ? brake : -brake)
            speed = min(maximumSpeed, max(0, speed + change))
        }
        if !legs.linking && elapsedKeys >= 17 {
            if input.side != direction {
                state = .idle
            } else if input.run && !stance.armed && obstacle == .clear && stance.phase != .lowering {
                state = right ? .runRight : .runLeft
            }
        }
        if input.chord && !stance.attacking {
            state = input.turn < 0 || (!right && input.turn == 0) ? .quickLeft : .quickRight
        }
        headingOffset = direction * 1024
    }

    private mutating func advanceSideRun(
        key: Int, obstacle: PlayerWall.Obstacle, contacts: Int,
        grounded: Bool, accel: Int, brake: Int
    ) {
        let right = state == .runRight
        let direction = right ? 1 : -1
        approach(13000, by: accel, braking: brake)
        if grounded { lift = state.hop(at: key) }
        if obstacle != .clear && runDistance >= Self.longRunDistance {
            if obstacle == .high {
                state = right ? .stumbleRight : .stumbleLeft
            } else {
                state = right ? .stopRight : .stopLeft
            }
        } else if obstacle != .clear || !input.run || input.side != direction {
            if obstacle == .clear && contacts >= Self.brakingContacts && speed >= Self.brakingSpeed
                && key >= (right ? 144 : 129)
            {
                state = right ? .stopRight : .stopLeft
            } else if !legs.linking && key >= (right ? 147 : 132) {
                state = .idle
            }
        }
        headingOffset = direction * 1024
    }

    private mutating func advanceQuickTurn(_ stance: Stance, key: Int, dt: Int) {
        reduce(2048 * dt / Self.referenceStep)
        headingOffset = 0
        let right = state == .quickRight
        if starting { turnStart = yaw }
        if !legs.linking {
            let difference = abs(turnStart - yaw)
            if abs(difference - 2048) < ((dt * 24) >> 4) {
                yaw = (turnStart + 2048) & 4095
                speed = 5734
                if key >= (right ? 213 : 226) {
                    let fast = input.run && !stance.armed
                    if input.forward {
                        state = fast ? .run : .walk
                    } else if input.back {
                        state = fast ? .jumpBack : .back
                    } else if input.side > 0 {
                        state = fast ? .runRight : .stepRight
                    } else if input.side < 0 {
                        state = fast ? .runLeft : .stepLeft
                    } else if key >= (right ? 216 : 229) {
                        state = .idle
                    }
                }
            } else {
                yaw = (yaw + ((dt * (right ? 24 : -24)) >> 4)) & 4095
            }
        }
    }

    private mutating func idle(_ stance: Stance, health: Int) -> Bool {
        if let row = stance.lowerRow {
            legs.equip(row, weapon: stance.weapon, restart: stance.restart, copy: stance.follow)
            guard !legs.linking, stance.upperLinked else { return false }
            if stance.phase.isSwing {
                // Legs that only stand ready under the swing of the torso can walk on.
                if legs.weaponTrack?.row == .ready { return legs.weaponTrack?.finished == true }
                // A chainsaw can keep cutting while Harry walks.
                return stance.weapon == .chainsaw
                    && (legs.status >= WeaponTrack.firstActionLink || legs.weaponTrack?.finished == true)
            }
            return legs.status >= WeaponTrack.firstActionLink || legs.weaponTrack?.finished == true
        }
        // Player_LowerBodyUpdate 4663–4670. A stop can reach idle while
        // the run-to-walk link still owns the pose. Re-enter idle on
        // the first active walk frame after that link finishes.
        let activeWalk = legs.motion == .walk && !legs.linking
        if legs.weaponTrack != nil || starting || activeWalk || legs.resetIdle
            || (!stance.armed && legs.motion == .idle && legs.exhaustion.tired(health: health))
        {
            let tired = !stance.armed && legs.exhaustion.tired(health: health)
            legs.select(tired ? .exhausted : .idle, restart: true)
        }
        let isSettled = !legs.linking && (!torso.linking || stance.promptGait)
        return stance.ready && (isSettled || stance.armed)
    }

    private mutating func reduce(_ value: Int) {
        speed = max(0, speed - value)
    }

    private mutating func approach(_ cap: Int, by acceleration: Int, braking: Int) {
        if speed > cap { speed = max(cap, speed - braking) } else { speed = min(cap, max(0, speed + acceleration)) }
    }

    // Player_PositionUpdate adjusts each component twice by the slope
    // cosine, then recomputes the signed magnitude before displacement.
    static func adjusted(_ speed: Int, along heading: Int, slope: SIMD2<Int>) -> Int {
        let v = GroanerMovement.offset(speed, along: heading)
        func adjust(_ value: Int, _ gradient: Int) -> Int {
            let c = CombatAngles.sine(1024 + (abs(gradient) >> 3))
            return (((value * c) >> 12) * c) >> 12
        }
        let x = adjust(v.x, slope.x), z = adjust(v.y, slope.y)
        let magnitude = CombatRoot.whole(x * x + z * z)
        return speed < 0 ? -magnitude : magnitude
    }

    func adjustedSpeed(slope: SIMD2<Int>) -> Int { Self.adjusted(speed, along: heading, slope: slope) }

    mutating func record(_ offset: SIMD3<Int>) {
        if state.running {
            let x = offset.x, y = offset.y, z = offset.z
            runDistance += CombatRoot.whole(x * x + y * y + z * z)
        } else {
            runDistance = 0
        }
    }
}
