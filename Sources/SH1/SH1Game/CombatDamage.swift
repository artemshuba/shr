import SHCore
import SH1Assets

/// An entry link and an active Anim_PlayOnce or Anim_PlayLoop row. Both use
/// Q12 time. The blend discards overshoot. Control reads the clamped key
/// before the next animation update, including on the terminal key.
struct CombatPlayback: Sendable {
    let clip: CombatClip
    private let linkRate: Int
    private let loops: Bool
    private(set) var blend = 0
    private(set) var time = 0

    init(_ clip: CombatClip, linkRate: Int, loops: Bool = false) {
        self.clip = clip
        self.linkRate = linkRate
        self.loops = loops
    }

    var active: Bool { blend == 4096 }
    var key: Int { clip.keys.lowerBound + (time >> 12) }
    var complete: Bool { active && key == clip.keys.upperBound }
    var pose: PoseSample {
        let after = loops && key == clip.keys.upperBound ? clip.keys.lowerBound : key + 1
        return PoseSample(frame: key, next: min(after, clip.keys.upperBound), fraction: Float(time & 4095) / 4096)
    }

    /// A Q12 rate replaces the row's own when the map computes it.
    mutating func advance(delta: Int, rate: Int? = nil) {
        guard delta > 0 else { return }
        guard active else {
            blend = min(4096, blend + linkRate * delta)
            return
        }

        time += ((rate ?? Int(clip.rate * 4096)) * delta) >> 12
        if loops {
            let length = clip.keys.count << 12
            time = (time % length + length) % length
        } else {
            time = max(0, min((clip.keys.count - 1) << 12, time))
        }
    }

    /// Anim_BlendLinear keeps its weight when a new row interrupts a link.
    /// Only a finished link starts the next one from zero.
    mutating func link(to next: Self) {
        let weight = active ? 0 : blend
        self = next
        blend = weight
    }

    /// Follow another actor's clock. The next update clamps to the row.
    mutating func seek(_ time: Int) {
        if active { self.time = time }
    }
}

/// An NPC writes damage or a grab at contact. Only the next
/// nonzero Player_Update may spend it. CharaFlag_Unk4 gates a new jump,
/// not damage already delivered by another attack.
struct PlayerInjury: Sendable {
    let difficulty: CombatDifficulty
    let location: Location

    /// Q12.
    static let fullHealth = 100 * 4096
    /// Rows 61 and 62, a boss pushes him backward or from behind.
    private static let pushBackClip = CombatClip(390...412, 20), pushFrontClip = CombatClip(423...451, 20)
    /// PlayerState_DamageFeetFront, something takes the ground from under his feet.
    private static let tripClip = CombatClip(816...830, 18)
    private static let deathKeys = 678...713
    /// The same fall where the clips of the fight with Cybil are, and what happens to him in her hands.
    private static let strangledDeathKeys = 693...728
    private static let chokeClip = CombatClip(934...973, 5)
    /// The keys of a fall that are heard: when he collapses, and when he hits the ground.
    private static let collapseKey = 12, groundKey = 32, chokedGroundKey = 30
    /// Row 50, PlayerState_InstantDeath. The fall is the same, but far slower.
    private static let swallowedClip = CombatClip(deathKeys, 3), swallowedLinkRate = 1
    /// SD_Call(4731), his cry as that state begins.
    static let swallowedVoice = 4731
    /// Row 100, PlayerState_Unk7. Lightning goes through him. The bank of Cybil's fight has the keys of MAP7_S03, 4 later.
    private static let shockClip = CombatClip(682...692, 15)
    /// WEAPON_ATTACK(AttackType_Unk67) and AttackType_MonsterIncubator, what the Incubator does to him.
    private static let lightning = 67, repulse = 68
    /// The attacks that hurt nobody who already reels.
    private static let pushes = [Bloodsucker.bite.rawValue, repulse]
    /// How many keys before the end of that fall the game is over.
    private static let swallowedRest = 25

    init(
        difficulty: CombatDifficulty = .normal, location: Location = .opening, health: Int = Self.fullHealth,
        healing: Int = 0
    ) {
        self.difficulty = difficulty
        self.location = location
        self.health = health
        self.healing = healing
    }

    private(set) var health: Int
    /// `healthSaturation`: the seconds in Q12 that an ampoule still heals.
    private(set) var healing: Int
    private(set) var pending = 0
    private(set) var attacker: Int?
    private(set) var hurtSound = CombatCue.bite
    private(set) var protection: Int?
    private(set) var animation: CombatPlayback?
    private(set) var pin: PlayerPin?
    /// A shot of Cybil's has thrown him down.
    private(set) var thrown: PlayerThrow?
    /// Where that throws him, a turn from the way he faces.
    private var throwTurn = 0
    private var cueActive = false
    private var pendingAttack = 43
    /// A reaction of the torso or the feet to an attack leaves attackReceived set until it ends.
    private var reelsFromAttack = false
    private(set) var headReaction = false
    /// The last key of a reaction that has just ended, until the next PAL poll is over.
    private var endedKey: Int?
    /// How a Bloodsucker or the Incubator has thrown Harry.
    private var push: InjuryMomentum?
    /// Lightning goes through him. He stands, and can be hurt all the same.
    private var isShocked = false
    /// damage.position, how hard the attacks since the last update have shoved him. Native Q12
    private var impact = SIMD3<Int>.zero
    /// What is left of it to do in this update, if it has started a reaction.
    private var jolt = PlayerJolt.none
    /// What it did on the last PAL poll, and whether he goes on like that.
    private var lastJolt = PlayerJolt.none, isGliding = false
    /// A slash shoves him bit by bit. All that comes before the next PAL poll counts as one blow, as one frame of the
    /// original adds it up.
    private var gathersJolt = false
    /// g_Player_DisableDamage. Nothing can hurt him any more, because the boss is dying.
    var isImmune = false
    /// The floor has jerked under him, and he is about to stumble.
    private(set) var isTripping = false
    /// He stumbles, and nothing has hurt him since.
    private(set) var isUnhurt = false
    /// The damage that the controller has not shaken for yet, Q12.
    private var wound = 0
    /// How the body of a boss pushes him about.
    var shove = PlayerShove()
    /// Whether he staggers from such a push, and which way.
    private(set) var staggersForward: Bool?
    /// PlayerState_InstantDeath. The jaws of the Split Head hold what is left of him.
    private(set) var isSwallowed = false
    /// The bank of the current action. Death keeps the one that it blends from.
    private(set) var bank = HarryReaction.torso

    var hp: Int { (max(0, health) + 4095) >> 12 }
    var dead: Bool { health <= 0 }
    var reacting: Bool { animation != nil && !dead }
    /// How Harry falls, from an edge or because something throws him on his back.
    private(set) var falls: PlayerFall?
    /// How he fell the last time. A scene in the mall asks for it later. Nil before the first fall.
    private(set) var lastWayDown: PlayerFall?
    /// How he moves on in that. The gasp on the ground is still to come at first.
    private var fallMomentum = InjuryMomentum.fall, hasGasped = false
    /// Harry lies still, or the jaws are done with him.
    var fallIsOver: Bool {
        if let thrown { return thrown.isOver(health: health) }
        guard dead, let animation else { return false }

        return animation.key >= animation.clip.keys.upperBound - (isSwallowed ? Self.swallowedRest : 0)
    }
    /// What keeps Harry going while he has no control.
    var momentum: InjuryMomentum {
        if let thrown { return thrown.stage == .flies ? .knockdown(turn: throwTurn) : .none }
        if falls != nil && !dead { return fallMomentum }
        if headReaction { return .stumble }

        return push ?? .none
    }

    /// The grab is pending or Harry is still pinned (attackReceived in the EUR source).
    var held: Bool { pin?.holding == true || (attacker != nil && PlayerPin.Hold(attack: pendingAttack) != nil) }
    /// attackReceived is set. Harry has not answered an attack yet, whatever it was, or he still reels from one. Any
    /// grab catches him then, and a hold lasts as long as this.
    var struck: Bool {
        attacker != nil || pin?.holding == true || thrown?.holding == true || (reelsFromAttack && reacting)
    }

    /// Whether an enemy holds him, or he lies on the floor.
    var isGripped: Bool { pin?.stage == .landing || pin?.stage == .held || thrown?.stage == .lies }

    /// What he has lost since the last call, Q12. One frame of the original adds it up. Nil when it is nothing.
    mutating func takeWound() -> Int? {
        defer { wound = 0 }
        return wound == 0 ? nil : wound
    }

    /// The medicine of the inventory.
    mutating func recover(to health: Int, healing: Int) {
        guard !dead else { return }

        self.health = min(Self.fullHealth, max(health, 0))
        self.healing = healing
    }

    /// Player_LogicUpdate, while an ampoule works.
    mutating func heal(delta: Int) {
        guard !dead else {
            healing = 0
            return
        }

        healing = max(0, healing - delta)
        if healing > 0 { health = min(Self.fullHealth, health + delta) }
    }

    /// Harry's inner volume while he falls or lies, or nil for the one that he always has.
    var body: PlayerThrow.Body? {
        if let thrown { return thrown.body }
        guard let falls, let animation, animation.active, !dead else { return nil }

        return falls.body(at: animation.key)
    }

    /// Player_ExtraStateSet. Harry falls, whatever he goes through.
    mutating func fall(_ side: PlayerFall = .backward, momentum: InjuryMomentum = .fall) {
        pin = nil
        forgetReaction()
        falls = side
        lastWayDown = side
        fallMomentum = momentum
        hasGasped = false
        animation = side.playback
    }

    /// Whether Harry is in the last pose of a fall, and would get up now.
    var hasFallen: Bool { falls != nil && !dead && animation?.complete == true }

    /// PlayerState_Death at the end of a fall into the depth.
    mutating func dieOfFall() {
        guard hasFallen else { return }

        health = -1
        cueActive = false
        forgetReaction()
        animation = CombatPlayback(CombatClip(Self.deathKeys, 10), linkRate: 10)
    }

    /// Player_DamageFeetFront. The floor has jerked under him.
    mutating func trip() { isTripping = !dead }

    /// Harry begins to stumble, whatever he does. It costs him no health.
    mutating func stumble() {
        guard isTripping, !dead else { return }

        isTripping = false
        pin = nil
        forgetReaction()
        isUnhurt = true
        cueActive = false
        bank = .feet
        animation = CombatPlayback(Self.tripClip, linkRate: 10)
    }

    /// Whether Harry hits the ground with this update.
    mutating func landsFall(isGrounded: Bool) -> Bool {
        guard falls != nil, !hasGasped, isGrounded else { return false }

        hasGasped = true
        return true
    }

    /// A Romper lands on Harry or a Stalker catches his legs. The attack
    /// itself does no damage.
    mutating func grab(from slot: Int, _ hold: PlayerPin.Hold) {
        guard !dead else { return }
        attacker = slot
        hurtSound = hold.hurtSound
        pendingAttack = hold.attack.rawValue
    }

    /// Damage from a hold that is no attack of its own (attacks 50 and 55). The cue
    /// stays that of the last attack.
    mutating func drain(_ damage: Int) {
        // Harry's death in a hold does not stop the drain.
        guard damage > 0 && (!dead || pin != nil || thrown != nil) else { return }

        pending += damage
    }

    /// Cybil shoves him with every blow, however it has hit him: damage.position.vz.
    mutating func jar() { impact.z = 4096 }

    mutating func contact(
        _ damage: Int, from slot: Int, sound: CombatCue = .bite, attack: Int = 43, push: SIMD3<Int> = .zero
    ) {
        guard damage > 0 && (!dead || pin != nil || thrown != nil) else { return }
        pending += damage
        impact &+= push
        if gathersJolt { jolt.push &+= push }
        attacker = slot
        hurtSound = sound
        pendingAttack = attack
    }

    /// The Incubator throws him back. It costs him next to nothing.
    ///
    /// - Parameter heading: Where he flies, 4096 units a turn.
    mutating func repel(from slot: Int, heading: Int) {
        guard !dead || pin != nil || thrown != nil else { return }

        pending = 1
        impact.y = heading
        attacker = slot
        hurtSound = .wound
        pendingAttack = Self.repulse
    }

    /// Lightning of the Incubator hits him.
    mutating func shock(_ damage: Int, from slot: Int) {
        contact(damage, from: slot, sound: .burn, attack: Self.lightning)
    }

    /// Where the attack that he has not answered yet comes from, if that is not where its enemy looks.
    var pendingHeading: Int? { attacker != nil && pendingAttack == Self.repulse ? impact.y : nil }

    /// Acid does no damage of its own. What it costs depends on what Harry is doing when it burns him.
    mutating func splash(_ kind: AcidStream.Kind, from slot: Int) {
        guard !dead else { return }

        attacker = slot
        hurtSound = .burn
        pendingAttack = kind.rawValue
    }

    /// The shove of the blow that has just made him react.
    mutating func takeJolt(isPoll: Bool) -> PlayerJolt {
        guard !gathersJolt || isPoll else { return .none }

        gathersJolt = false
        defer { jolt = .none }
        if isPoll || jolt != .none { lastJolt = jolt }
        return jolt
    }

    // Player_ReceiveDamage uses the difference of the two actors' Q12
    // rotations. The MAP0_S00 remap table selects rows 210 through 213.
    // The other maps have the same movements at their own speeds.
    static func reaction(_ heading: Int, at location: Location = .opening) -> CombatClip {
        let (along, aside) = (location.hurtRates.x, location.hurtRates.y)
        return switch heading & 4095 {
        case 512..<1536: CombatClip(777...789, aside)
        case 1536..<2560: CombatClip(718...732, along)
        case 2560..<3584: CombatClip(758...770, aside)
        default: CombatClip(737...751, along)
        }
    }

    // MARK: - The body of a boss

    /// sharedFunc_800D2E8C. A boss presses into Harry and moves him by `offset`. The damage ignores the difficulty.
    ///
    /// - Parameters:
    ///   - force: How hard it hits him, or nil between two frames of the original.
    ///   - offset: Where he has to go, native Q12.
    /// - Returns: What he cries out.
    mutating func press(
        _ force: SIMD2<Int>?, offset: SIMD2<Int>, yaw: Int, changingGait: Bool, isBossAlive: Bool
    ) -> [CombatCue] {
        if let force { shove.press(force) }
        if offset != .zero { shove.offset = offset }
        guard let force, force != .zero, isBossAlive, !dead, !changingGait else { return [] }

        let impact = PlayerShove.Impact(force)
        var cries = [CombatCue]()
        switch shove.strike(force, yaw: yaw) {
        case .stagger(let forward) where staggersForward == nil:
            shove.blow = .stagger(forward: forward)
            cries.append(.wound)
        case .knock(let turn) where !reacting: shove.blow = .knock(turn: turn)
        case .knock, .stagger, .death, .swallowed, nil: break
        }
        if impact.knocks && impact.isLight && !shove.hasCried {
            shove.hasCried = true
            cries.append(.bite)
        }
        health -= impact.damage
        wound += impact.damage
        if dead { shove.blow = .death }
        return cries
    }

    /// The jaws of the Split Head have closed on him.
    mutating func swallow() {
        if !dead { shove.blow = .swallowed }
    }

    /// Starts what the last push has done to him. Returns false when there is nothing, or when it has to wait.
    mutating func receiveBlow(changingGait: Bool) -> Bool {
        guard let blow = shove.blow, blow != .swallowed || !changingGait || reacting else { return false }

        shove.blow = nil
        staggersForward = nil
        headReaction = false
        push = nil
        isShocked = false
        falls = nil
        thrown = nil
        cueActive = false
        bank = .torso
        switch blow {
        case .knock(let turn):
            let clip = Self.reaction(turn, at: location)
            if !ends(with: clip) { animation = CombatPlayback(clip, linkRate: 10) }
        case .stagger(let forward):
            let clip = forward ? Self.pushFrontClip : Self.pushBackClip
            guard !ends(with: clip) else { break }

            staggersForward = forward
            animation = CombatPlayback(clip, linkRate: 10)
        case .death:
            health = -1
            animation = CombatPlayback(CombatClip(Self.deathKeys, 10), linkRate: 10)
        case .swallowed:
            health = -1
            isSwallowed = true
            animation = CombatPlayback(Self.swallowedClip, linkRate: Self.swallowedLinkRate)
        }
        return true
    }

    // MARK: - Attacks

    /// The attacker's heading is read when Harry processes the contact.
    /// A gait link defers the attack. A hit during a torso reaction still
    /// spends HP, without replaying the cue or restarting the animation.
    /// Getting up after a pin accepts a new attack like normal control does.
    mutating func receive(heading: Int, changingGait: Bool) -> Bool {
        if isImmune {
            dropContact()
            return false
        }
        if let pin, pin.stage != .rising { return receivePinned() }
        if thrown != nil { return receiveThrown() }

        burn(changingGait: changingGait)
        let grab = attacker == nil ? nil : PlayerPin.Hold(attack: pendingAttack)
        guard pending != 0 || grab != nil, !dead, !changingGait || reacting else { return false }
        let first = !reacting, cries = first || isUnhurt
        isUnhurt = false
        if !first {
            meetAnotherHit()
            if attacker != nil { reelsFromAttack = !headReaction && falls == nil && !isShocked }
        }
        let hurt = pending != 0, impact = impact
        spend()
        pin = nil
        if let grab, !dead {
            // The torso states ignore a grab.
            guard first else { return false }
            pin = PlayerPin(grab, heading: heading)
            bank = grab.bank
            cueActive = hurt
            return hurt
        }
        if dead || first {
            // Player_ReceiveDamage uses the strike ID, independently
            // of the hurt cue (40 and 41 play the same sound).
            headReaction =
                !dead && ([41, 42].contains(pendingAttack) || AcidStream.Kind(rawValue: pendingAttack) != nil)
            let clip: CombatClip
            if dead {
                clip = lastFall()
            } else if pendingAttack == PlayerThrow.attack.rawValue {
                return beThrown(heading: heading, hurt: hurt)
            } else if pendingAttack == Self.lightning {
                bank = .strangled
                clip = Self.shockClip
            } else {
                bank = pendingAttack == 53 ? .feet : .torso
                if bank == .feet {
                    // player_control.c 7329, 2421. The unsigned cutoff
                    // is Q12_ANGLE(179.95), one unit short of half a turn.
                    clip = CombatClip((heading & 4095) < 2047 ? 816...830 : 801...815, 18)
                } else {
                    clip = headReaction ? CombatClip(801...815, 15) : Self.reaction(blowTurn(heading), at: location)
                }
            }
            if !dead && ends(with: clip) { return cries }
            isShocked = !dead && pendingAttack == Self.lightning
            jolt = PlayerJolt(push: dead || pendingAttack == Self.repulse ? .zero : impact)
            gathersJolt = !dead && PuppetSlash.isAttack(pendingAttack)
            reelsFromAttack = !dead && !headReaction && !isShocked
            push = dead ? nil : throwing(heading: GroanerMovement.signed(heading))
            // Death keeps the weight of a blend that it interrupts.
            var playback = animation ?? CombatPlayback(clip, linkRate: 10)
            if !first { playback.link(to: CombatPlayback(clip, linkRate: 10)) }
            animation = playback
            cueActive = false
        }
        return cries
    }

    /// Player_ReceiveDamage lets acid cost ten points, whatever else has hit him. It does nothing while he reacts.
    private mutating func burn(changingGait: Bool) {
        guard attacker != nil, AcidStream.Kind(rawValue: pendingAttack) != nil, !dead, !changingGait || reacting else {
            return
        }

        if reacting {
            if pending == 0 { attacker = nil }
        } else {
            pending = AcidStream.damage
        }
    }

    /// Player_LogicUpdate ends a reaction as soon as Harry is in the last pose of it. Right after a reaction he still is, so
    /// the same one again is over at once: the blow hurts, and that is all.
    private mutating func ends(with clip: CombatClip) -> Bool {
        guard animation == nil, clip.keys.upperBound == endedKey else { return false }

        if protection == nil { protection = 0 }
        forgetReaction()
        return true
    }

    private func throwing(heading: Int) -> InjuryMomentum? {
        switch pendingAttack {
        case Bloodsucker.bite.rawValue: .push(turn: heading)
        case Self.repulse: .repulse(turn: heading)
        default: nil
        }
    }

    /// While Harry reacts to anything, what only throws him costs no health. Any other hit ends his flight.
    private mutating func meetAnotherHit() {
        if Self.pushes.contains(pendingAttack) {
            pending = 0
            isGliding = isShocked && lastJolt != .none
        } else {
            push = nil
        }
    }

    /// The grab branches of Player_ReceiveDamage. One cue covers a pulse,
    /// and an update without damage arms the next. Only the hold on the
    /// ground outlives Harry. It ends with its own timer.
    private mutating func receivePinned() -> Bool {
        guard let pin else { return false }
        let hurt = pending != 0
        let cue = hurt && !cueActive
        if hurt { cueActive = true } else if pin.stage == .held { cueActive = false }
        spend()
        if dead && !pin.outlivesHarry {
            self.pin = nil
            cueActive = false
            let fall = CombatPlayback(lastFall(), linkRate: 10)
            animation = pin.playback
            animation?.link(to: fall)
        }
        return cue
    }

    /// Cybil hits with the side of her arm. The original turns her by a quarter to tell where the blow comes from.
    private func blowTurn(_ heading: Int) -> Int {
        let blows = [MonsterCybilControl.pistolBlow.rawValue, MonsterCybilControl.handBlow.rawValue]
        return blows.contains(pendingAttack) ? heading - 1024 : heading
    }

    /// How he dies. In Cybil's hands he chokes: PlayerState_Unk36.
    private mutating func lastFall() -> CombatClip {
        guard pendingAttack == MonsterCybilControl.grab.rawValue else {
            return CombatClip(bank == .strangled ? Self.strangledDeathKeys : Self.deathKeys, 10)
        }

        bank = .strangled
        return Self.chokeClip
    }

    // MARK: - A shot of Cybil's

    private mutating func beThrown(heading: Int, hurt: Bool) -> Bool {
        let thrown = PlayerThrow(heading: heading)
        self.thrown = thrown
        throwTurn = GroanerMovement.signed(heading)
        animation = PlayerThrow.playback(.flies, thrown.side)
        bank = .strangled
        push = nil
        reelsFromAttack = false
        cueActive = hurt
        return true
    }

    /// Hits do no more than hurt him, with one cry for all until he lies. There he does not even die of them at once.
    private mutating func receiveThrown() -> Bool {
        let lies = thrown?.stage == .lies, hurt = pending != 0, cue = hurt && !cueActive
        if hurt { cueActive = true } else if lies { cueActive = false }
        spend()
        if dead && !lies {
            thrown = nil
            cueActive = false
            let fall = CombatPlayback(lastFall(), linkRate: 10)
            animation?.link(to: fall)
        }
        return cue
    }

    /// One update of him thrown, after `advance(delta:)`.
    mutating func tumble(_ step: CombatStep, pressed: Bool) {
        guard var thrown, var animation else { return }

        let stage = thrown.stage
        let outcome = thrown.advance(
            step, playback: &animation, pressed: pressed, health: health, difficulty: difficulty)
        if outcome.protects && protection == nil { protection = 0 }
        if thrown.stage == .rises && stage != .rises { cueActive = false }
        self.thrown = thrown
        self.animation = animation
        if outcome.finished {
            self.animation = nil
            cueActive = false
            forgetReaction()
        }
    }

    /// Player_ReceiveDamage takes no damage while he has no control, and the attack is gone when he gets it back.
    mutating func dropContact() {
        pending = 0
        impact = .zero
        attacker = nil
    }

    /// A scene takes him out of whatever he goes through.
    mutating func stand() {
        dropContact()
        pin = nil
        guard !dead else { return }

        animation = nil
        forgetReaction()
    }

    private mutating func forgetReaction() {
        reelsFromAttack = false
        isUnhurt = false
        headReaction = false
        push = nil
        isShocked = false
        falls = nil
        thrown = nil
        staggersForward = nil
        shove.hasCried = false
        bank = .torso
    }

    private mutating func spend() {
        // The opening doubles what he loses, not the blow that he feels.
        wound += location == .opening ? pending : difficulty.damage(pending, at: location)
        health -= difficulty.damage(pending, at: location)
        pending = 0
        impact = .zero
        attacker = nil
        if health < 0 { health = -1 }
    }

    /// One update of the pin, after `advance(delta:)` has aged the protection
    /// written by the previous one.
    mutating func struggle(
        _ step: CombatStep, captor: PlayerPin.Captor, placement: inout PlayerPin.Placement,
        pressed: Bool
    ) -> PlayerPin.Outcome {
        guard var pin else { return PlayerPin.Outcome() }
        let stage = pin.stage
        let outcome = pin.advance(
            step, captor: captor, placement: &placement, pressed: pressed,
            health: health, difficulty: difficulty)
        // func_8007FD4C and the end of the release both clear the cue latch.
        if pin.stage != stage && stage != .landing { cueActive = false }
        if outcome.protects && protection == nil { protection = 0 }
        self.pin = pin
        if outcome.finished {
            self.pin = nil
            bank = .torso
        }
        return outcome
    }

    /// Player_LogicUpdate increments timer_110 before the state switch.
    /// The torso branch sets the flag even on the poll returning to None.
    /// Normal control resumes on the following poll.
    ///
    /// - Parameter control: The seconds since the last PAL poll on a poll, 0 between two, or nil if every update is one.
    mutating func advance(delta: Int, control: Int? = nil) -> CombatCue? {
        guard delta > 0 else { return nil }

        let control = control ?? delta
        if control > 0 { endedKey = nil }
        if isGliding {
            // A push takes the place of the lightning. He slides on, and brakes at full strength.
            isGliding = false
            jolt = PlayerJolt(push: lastJolt.push, loss: lastJolt.loss + InjuryMomentum.slideDrag(control))
        }
        if let protection {
            let elapsed = protection + delta
            self.protection = elapsed > difficulty.protection ? nil : elapsed
        }
        guard thrown == nil, let current = animation else { return nil }
        var cue: CombatCue?
        if isSwallowed {
            // Nothing of the fall is heard in there.
        } else if dead {
            // func_80071620 uses one latch shared by the two sound keys.
            let offset = current.key - current.clip.keys.lowerBound
            let ground = current.clip.keys == Self.chokeClip.keys ? Self.chokedGroundKey : Self.groundKey
            let hit = offset == Self.collapseKey || offset >= ground
            if hit && !cueActive { cue = offset == Self.collapseKey ? .collapse : .ground }
            cueActive = hit
        } else {
            if protection == nil { protection = 0 }
            if current.complete {
                endedKey = current.clip.keys.upperBound
                animation = nil
                forgetReaction()
                return nil
            }
        }
        animation?.advance(delta: delta)
        return cue
    }
}

/// func_80070DF0. The selector arms a full-body action, then the
/// controller reads the incoming key on each positive update. The right
/// foot sampled after animation is the origin of the next facing check.
struct FinisherPlayback: Sendable {
    let move: FinishingMove
    private(set) var playback: CombatPlayback
    private(set) var released = false
    /// The attack that stands in for the weapon's own one. func_80070DF0 sets it with the first
    /// check and gives the weapon its attack back on release.
    private(set) var weaponAttack: MeleeSweep.Attack?
    private(set) var box = SIMD2<Int>.zero  // Q12 X/Z in game space
    private let fromKey: Int

    init(_ move: FinishingMove, from key: Int) {
        self.move = move
        playback = CombatPlayback(move.clip, linkRate: 5)
        fromKey = key
    }

    var slot: Int? { released ? nil : move.slot }
    var strike: MeleeSweep.Attack { move.action == .kick ? .kick : .stomp }
    var footPose: PoseSample {
        if playback.active { return playback.pose }
        return PoseSample(frame: fromKey, next: playback.key, fraction: Float(playback.blend) / 4096)
    }

    // Lateral displacements in centimetres. The outer cylinder stays put.
    private static let kick = [
        0, 0, 1, 2, 3, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 20, 18, 16, 14, 10, 8, 6, 4, 3, 2, 1, 0, 0,
    ]
    private static let stomp = [0, 0, 1, 3, 5, 7, 9, 11, 13, 15, 17, 18, 17, 15, 12, 8, 4, 0]

    /// Turns to the enemy and plays the move.
    ///
    /// The incoming key decides whether the foot is checked. The returned offset is the advanced key,
    /// as Player_CombatUpdate runs after the animation.
    mutating func advance(_ time: CombatStep, heading: Int, bearing: Int) -> (yaw: Int, offset: Int?) {
        guard time.delta > 0 && !released else { return (heading, nil) }
        var yaw = heading & 4095
        let error = AimSteering.difference(yaw, bearing & 4095)
        // 8.5 degrees truncates to 96. There is no snap inside this band.
        if time.control > 0 && abs(error) >= 96 { yaw = (yaw + error.signum() * 96) & 4095 }
        let offset = playback.key - playback.clip.keys.lowerBound
        let check = playback.active && strike.window.contains(offset)
        if check { weaponAttack = strike }
        if playback.complete {
            released = true
            weaponAttack = nil
            box = .zero
        } else if playback.active {
            let cm = move.action == .kick ? Self.kick[offset] : Self.stomp[offset]
            let side = -(cm * 4096 / 100)
            box.x = (side * CombatAngles.sine(yaw + 1024)) >> 12
            box.y = -((side * CombatAngles.sine(yaw)) >> 12)
        }
        playback.advance(delta: time.delta)
        return (yaw, check ? playback.key - playback.clip.keys.lowerBound : nil)
    }
}
