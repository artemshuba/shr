import SH1Assets

package enum CombatKey: Sendable {
    case select(Weapon), aim, attack, reload
}

/// Buttons arrive between simulation polls. Preserve a held aim through
/// injury, but discard queued equipment changes and the attack history.
struct WeaponInput: Sendable {
    typealias Phase = WeaponPhase

    /// "Switch" in the options: a press readies the weapon, and the next one lowers it.
    var switchesAim = false {
        didSet {
            guard switchesAim != oldValue else { return }

            aim = !switchesAim && isAimHeld
            hasAimPress = false
        }
    }
    /// Whether the weapon is to be ready.
    private(set) var aim = false
    /// The aim button as it is held now.
    private(set) var isAimHeld = false
    private var hasAimPress = false
    /// The attack button as it is held now, whatever the trigger makes of it.
    private(set) var attack = false
    private(set) var selection: Weapon?
    private var reload = false
    var trigger = CombatTrigger()

    mutating func set(_ key: CombatKey, down: Bool, phase: Phase, reacting: Bool, finishing: Bool) {
        switch key {
        case .select(let value):
            if down && !reacting { selection = value }
        case .aim:
            if switchesAim {
                hasAimPress = hasAimPress || down && !isAimHeld
            } else {
                aim = down
            }
            isAimHeld = down
        case .attack:
            attack = down
            trigger.set(down, queue: !reacting && !finishing && phase != .swing && phase != .reload)
        case .reload:
            if down && !reacting { reload = true }
        }
    }

    /// Lets go of every button.
    mutating func release() {
        let keepsPresses = trigger.keepsPresses, switchesAim = switchesAim
        self = WeaponInput()
        trigger.keepsPresses = keepsPresses
        self.switchesAim = switchesAim
    }

    /// `g_Player_IsAiming` holds a press for one poll, and only a hanging or a ready weapon looks at it.
    mutating func sampleAim(poll: Bool, isHeeded: Bool) {
        guard switchesAim, poll else { return }

        if hasAimPress && isHeeded { aim.toggle() }
        hasAimPress = false
    }

    /// `isAiming` ends with an injury or another weapon. A button that is still held readies the weapon again.
    mutating func dropAim() {
        if switchesAim { aim = false }
    }

    mutating func interrupt() {
        reload = false
        selection = nil
        trigger.clearHistory()
    }

    mutating func takeSelection(replacing current: Weapon) -> Weapon? {
        defer { selection = nil }
        guard let selection, selection != current else { return nil }
        reload = false
        return selection
    }

    /// Called only when the current animation permits a new action. Manual
    /// reload takes priority. An automatic reload requires an empty raised gun.
    mutating func nextPhase(
        _ phase: Phase, weapon: Weapon, track: WeaponTrack?, ammunition: CombatAmmunition
    ) -> Phase? {
        defer { reload = false }
        let wantsAttack = trigger.requested, raises = aim || (wantsAttack && trigger.keepsPresses)
        if phase == .aiming && !raises && !reload { return .lowering }
        if reload && ammunition.canReload(weapon) { return .reload }
        if phase == .lowered { return raises ? .raising : nil }
        guard wantsAttack, track?.finished == true || (weapon.isGasPowered && track?.linking == false) else {
            return nil
        }
        if weapon.isMelee {
            guard let choice = trigger.choice else { return nil }
            trigger.consume()
            return choice == .hold && weapon != .drill ? .heavy : .swing
        }
        if ammunition[weapon].loaded == 0 && ammunition.canReload(weapon) { return .reload }
        trigger.consume()
        return .priming
    }
}

/// Active gun rows of the EUR weapon table. Angles use one turn = 4096.
/// ring and step are decoded once from the spread byte and D_800AFD1C.
struct GunAttack: Sendable {
    let row, capacity, damage, bloodSize: Int
    let range, shock, shotSound, reloadOffset: Int
    let pellets, inaccuracy, ring, step: Int
    /// `hitKeyframeCount`: the keys of the animation until the attack is over.
    let window: Int

    static let handgun = GunAttack(
        row: 32, capacity: 15, damage: 100, bloodSize: 3,
        range: 12, shock: 0, shotSound: 1283, reloadOffset: 37,
        pellets: 1, inaccuracy: 68, ring: 4096, step: 16, window: 5)
    static let rifle = GunAttack(
        row: 33, capacity: 6, damage: 350, bloodSize: 3,
        range: 15, shock: 2048, shotSound: 1290, reloadOffset: 24,
        pellets: 1, inaccuracy: 34, ring: 4096, step: 16, window: 5)
    // Row 35 carries the single inventory item through every shot.
    static let blaster = GunAttack(
        row: 35, capacity: 1, damage: 50, bloodSize: 2,
        range: 15, shock: 0, shotSound: 1299, reloadOffset: 0,
        pellets: 1, inaccuracy: 0, ring: 4096, step: 16, window: 3)
    static let shotgun = GunAttack(
        row: 34, capacity: 6, damage: 50, bloodSize: 2,
        range: 12, shock: 1024, shotSound: 1287, reloadOffset: 23,
        pellets: 12, inaccuracy: 170, ring: 341, step: 5, window: 5)
}

extension Weapon {
    var gun: GunAttack? {
        switch self {
        case .handgun: .handgun
        case .shotgun: .shotgun
        case .rifle: .rifle
        case .blaster: .blaster
        case .pipe, .knife, .axe, .hammer, .katana, .chainsaw, .drill: nil
        }
    }

    var capacity: Int { gun?.capacity ?? 0 }
    var freeRaise: WeaponTrack.Row { self == .rifle ? .change : .ready }
    var lockKey: Int { WeaponTrack(.locked, weapon: self, key: 0).end }
    var shotKey: Int { WeaponTrack(.shot, weapon: self, key: 0).start }
    /// The attack number that enemies read, equal to the row in the weapon table.
    var shotID: Int {
        guard let gun else { preconditionFailure("Only ranged attacks have shot IDs") }
        return gun.row
    }
}

/// The equipped weapon and its ammunition are separate inventory entries.
/// Combat Test can substitute infinite reserve without changing stored counts.
struct CombatAmmunition: Sendable {
    struct Count: Equatable, Sendable {
        var loaded, reserve: Int
    }

    var unlimited: Bool
    private var slots: [Count]

    /// func_8004F190 joins the rounds of a gun up to this.
    private static let mostRounds = 200

    init(unlimited: Bool = true, inventory: [Weapon: Count] = [:]) {
        self.unlimited = unlimited
        slots = Weapon.allCases.map { weapon in
            let count =
                inventory[weapon] ?? Count(loaded: weapon.capacity, reserve: weapon.hasMagazine ? weapon.capacity : 0)
            precondition((0...weapon.capacity).contains(count.loaded) && count.reserve >= 0)
            return count
        }
    }

    subscript(_ weapon: Weapon) -> Count { slots[weapon.rawValue] }

    func canReload(_ weapon: Weapon) -> Bool {
        weapon.hasMagazine && self[weapon].loaded < weapon.capacity && (unlimited || self[weapon].reserve > 0)
    }

    /// Whether any of these guns can still fire.
    func hasRounds(for weapons: [Weapon]) -> Bool {
        weapons.contains { weapon in
            weapon.gun != nil && (unlimited || self[weapon].loaded > 0 || self[weapon].reserve > 0)
        }
    }

    // Items_AmmoReloadCompute. Raising a gun and completing a reload
    // both write back to the same pair of inventory entries.
    mutating func refill(_ weapon: Weapon) {
        guard weapon.hasMagazine else { return }
        let missing = weapon.capacity - self[weapon].loaded
        let amount = unlimited ? missing : min(missing, self[weapon].reserve)
        slots[weapon.rawValue].loaded += amount
        if !unlimited { slots[weapon.rawValue].reserve -= amount }
    }

    /// Harry finds rounds for a gun.
    mutating func add(_ rounds: Int, for weapon: Weapon) {
        slots[weapon.rawValue].reserve = min(Self.mostRounds, self[weapon].reserve + rounds)
    }

    /// Harry finds a gun with rounds in it.
    mutating func load(_ weapon: Weapon, with rounds: Int) {
        guard weapon.hasMagazine else { return }

        slots[weapon.rawValue].loaded = min(weapon.capacity, rounds)
    }

    /// What the inventory leaves.
    mutating func set(_ count: Count, for weapon: Weapon) {
        slots[weapon.rawValue] = Count(
            loaded: min(weapon.capacity, max(0, count.loaded)), reserve: max(0, count.reserve))
    }

    /// The guns and the rounds among the things of an inventory.
    mutating func keep(_ counts: [StoryItem: Int]) {
        for weapon in Weapon.allCases where weapon.hasMagazine {
            guard let gun = StoryItem(weapon) else { continue }

            let reserve = StoryItem(roundsFor: weapon).flatMap { counts[$0] } ?? 0
            set(Count(loaded: counts[gun] ?? 0, reserve: reserve), for: weapon)
        }
    }

    mutating func fire(_ weapon: Weapon) -> Bool {
        guard self[weapon].loaded > 0 else { return false }
        if weapon.hasMagazine { slots[weapon.rawValue].loaded -= 1 }
        return true
    }
}

/// Player_Controller samples once per nonzero player update. The two
/// decisions survive one more poll. Aimed firearms bypass the filter.
struct AttackHistory: Sendable {
    enum Choice: Sendable { case tap, hold, fire }
    private(set) var held = 0
    private(set) var attacking = 0
    private(set) var shooting = 0

    mutating func poll(down: Bool, aimedGun: Bool) -> Choice? {
        if aimedGun {
            // The PAL action mask (Cross) shifts out on the next melee poll.
            shooting = down ? 1 << 14 : 0
            attacking = shooting
            return down ? .fire : nil
        }
        held = (held << 1 & 31) | (down ? 1 : 0)
        attacking = (attacking << 1 & 3) | (held & 15 == 15 ? 1 : 0)
        shooting = (shooting << 1 & 3) | (held != 0 && held & 17 == 0 ? 1 : 0)
        if shooting != 0 { held = 0 }
        if attacking != 0 { return .hold }
        return shooting != 0 ? .tap : nil
    }
}

/// Combat Test lets Space raise a weapon and attack with one press.
/// Keep that request through the raise, but never queue a second swing
/// outside the key window. A tap between samples gets one held sample.
struct CombatTrigger: Sendable {
    /// Whether a press raises the weapon and waits until Harry is ready. The recordings of the demos need the
    /// original, which only knows what the last polls have read.
    var keepsPresses = true
    private var history = AttackHistory()
    private var unpolled = false
    private var down = false
    private var queued = false
    private var buffered: AttackHistory.Choice?
    private var consumedTap = false
    private(set) var pulse: AttackHistory.Choice?
    var requested: Bool { keepsPresses ? queued || down : pulse != nil }
    var shooting: Bool { history.shooting != 0 }
    var choice: AttackHistory.Choice? { buffered ?? pulse }

    mutating func set(_ pressed: Bool, queue: Bool) {
        if pressed && !down {
            unpolled = true
            if queue && keepsPresses { queued = true }
        }
        down = pressed
    }

    mutating func sample(poll: Bool, aimedGun: Bool) {
        pulse = nil
        guard poll else { return }
        pulse = history.poll(down: down || unpolled, aimedGun: aimedGun)
        // The carried tap normally falls on the first attack link.
        // At 120 Hz the link can finish before that poll. Preserve
        // the original shift register without counting one tap twice.
        if keepsPresses && consumedTap && history.shooting == 2 { pulse = nil }
        consumedTap = false
        unpolled = false
        if queued && buffered == nil { buffered = pulse }
    }

    mutating func consume() {
        consumedTap = history.shooting == 1
        buffered = nil
        queued = false
    }

    mutating func clearHistory() {
        consume()
        unpolled = false
        pulse = nil
        history = AttackHistory()
        consumedTap = false
    }
}

/// AimStartTargetLock and AimTargetLockSwitch share the same controller.
/// The body can move during the raise, but angleToTarget keeps its own history.
struct AimSteering: Sendable {
    private(set) var body, aim: Int
    private(set) var aligned = false
    private var updates = 0

    init(body: Int, aim: Int) {
        self.body = body & 4095
        self.aim = aim & 4095
    }

    /// Something else turned the body.
    mutating func face(_ heading: Int) {
        body = heading & 4095
    }

    // Math_ShortestAngleGet chooses the opposite sign on an exact half turn.
    static func difference(_ from: Int, _ to: Int) -> Int {
        let d = to - from
        return abs(d) < 2048 ? d : d - d.signum() * 4096
    }

    mutating func step(from heading: Int, to bearing: Int, extra: Bool, atEnd: Bool, delta: Int) {
        guard delta > 0 else { return }
        updates += 1
        body = heading & 4095
        let target = bearing & 4095
        let offset = Self.difference(body, target)
        if extra {
            let error = Self.difference(aim, target)
            if abs(error) <= 128 {
                aim = (body + max(-384, min(384, offset))) & 4095
                aligned = true
                return
            }
            // The sign is applied before the arithmetic shift.
            aim = (aim + ((error.signum() * min(4095, 15 * delta)) >> 4)) & 4095
        } else {
            if atEnd || abs(offset) < 128 {
                body = target
                aim = target
                aligned = true
                return
            }
            aim = body
            let speed = min(4095, (12 + 3 * updates) * delta)
            body = (body + ((offset.signum() * speed) >> 4)) & 4095
        }
        aligned = false
    }

    // Player_CombatAnimUpdate 2927–2958. The pipe repeats search mode 5
    // and only turns when the same slot wins again with extra aim off.
    static func pipe(body: Int, target: Int, delta: Int) -> Int {
        let offset = difference(body & 4095, target & 4095)
        guard delta > 0 else { return body & 4095 }
        if abs(offset) < 128 { return target & 4095 }
        return (body + ((offset.signum() * delta * 15) >> 4)) & 4095
    }
}

/// AimTargetLockSwitch on the player update clock. The angle to the
/// target and Harry's body yaw are distinct, in 4096 units per turn.
struct AimSwitch: Sendable {
    enum Stage { case turning, locked, attack, fire, lost }

    private(set) var stage = Stage.turning
    private var steering: AimSteering
    var body: Int { steering.body }
    var aim: Int { steering.aim }
    private(set) var track: WeaponTrack
    var key: Int { track.key }
    let throughAttack: Bool

    init(body: Int, aim: Int, weapon: Weapon, throughAttack: Bool, key: Int? = nil) {
        steering = AimSteering(body: body, aim: aim)
        self.track = WeaponTrack(.change, weapon: weapon, key: key ?? weapon.lockKey)
        self.throughAttack = throughAttack
    }

    mutating func face(_ heading: Int) {
        steering.face(heading)
    }

    // Player_UpperBodyMainUpdate reads the previous key. Only then does
    // Player_AnimUpdate run the blend (100/s) or advance the active row.
    mutating func step(target: Int?, extra: Bool, delta: Int) {
        guard delta > 0, stage != .lost, stage != .fire else { return }
        if stage == .attack {
            if key == track.weapon.shotKey {
                stage = .fire
            } else {
                if track.row != .shot { track = WeaponTrack(.shot, weapon: track.weapon, key: key) }
                track.advance(delta)
            }
            return
        }
        guard let target else {
            stage = .lost
            return
        }
        if stage == .turning {
            let from = body
            steering.step(from: from, to: target, extra: extra, atEnd: track.finished, delta: delta)
            if steering.aligned && key == track.weapon.lockKey { stage = throughAttack ? .attack : .locked }
        }
        track.advance(delta)
    }

    var ready: Bool { stage == .locked && track.finished }

    mutating func requestAttack() {
        stage = .attack
    }
}
