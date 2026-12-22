import SH1Assets

extension Weapon {
    var capacity: Int {
        switch self {
        case .handgun: 15
        case .shotgun: 6
        case .pipe: 0
        }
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

    init(unlimited: Bool = true, inventory: [Weapon: Count] = [:]) {
        self.unlimited = unlimited
        slots = Weapon.allCases.map { weapon in
            let count = inventory[weapon] ?? Count(loaded: weapon.capacity, reserve: weapon.capacity)
            precondition((0...weapon.capacity).contains(count.loaded) && count.reserve >= 0)
            return count
        }
    }

    subscript(_ weapon: Weapon) -> Count { slots[weapon.rawValue] }

    func canReload(_ weapon: Weapon) -> Bool {
        self[weapon].loaded < weapon.capacity && (unlimited || self[weapon].reserve > 0)
    }

    // Items_AmmoReloadCompute. Raising a gun and completing a reload
    // both write back to the same pair of inventory entries.
    mutating func refill(_ weapon: Weapon) {
        let missing = weapon.capacity - self[weapon].loaded
        let amount = unlimited ? missing : min(missing, self[weapon].reserve)
        slots[weapon.rawValue].loaded += amount
        if !unlimited { slots[weapon.rawValue].reserve -= amount }
    }

    mutating func fire(_ weapon: Weapon) -> Bool {
        guard self[weapon].loaded > 0 else { return false }
        slots[weapon.rawValue].loaded -= 1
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
    private var history = AttackHistory()
    private var unpolled = false
    private var down = false
    private var queued = false
    private var buffered: AttackHistory.Choice?
    private(set) var pulse: AttackHistory.Choice?
    var requested: Bool { queued || down }
    var choice: AttackHistory.Choice? { buffered ?? pulse }

    mutating func set(_ pressed: Bool, queue: Bool) {
        if pressed && !down {
            unpolled = true
            if queue { queued = true }
        }
        down = pressed
    }

    mutating func sample(poll: Bool, aimedGun: Bool) {
        pulse = nil
        guard poll else { return }
        pulse = history.poll(down: down || unpolled, aimedGun: aimedGun)
        unpolled = false
        if queued && buffered == nil { buffered = pulse }
    }

    mutating func consume() {
        buffered = nil
        queued = false
    }

    mutating func clearHistory() {
        consume()
        unpolled = false
        pulse = nil
        history = AttackHistory()
    }
}

/// AimTargetLockSwitch on the player update clock. The angle to the
/// target and Harry's body yaw are distinct, in 4096 units per turn.
struct AimSwitch: Sendable {
    enum Stage { case turning, locked, attack, fire, lost }

    private(set) var stage = Stage.turning
    private(set) var body, aim: Int
    private(set) var key: Int
    private var updates = 0
    private var linked = false
    private var time = 0
    private let rate: Int
    private let throughAttack: Bool

    init(body: Int, aim: Int, weapon: Weapon, throughAttack: Bool, key: Int = 592) {
        self.body = body & 4095
        self.aim = aim & 4095
        self.key = key
        self.throughAttack = throughAttack
        rate = weapon == .handgun ? 40 : 30
    }

    // Math_ShortestAngleGet chooses the opposite sign on an exact half turn.
    private func difference(_ from: Int, _ to: Int) -> Int {
        let d = to - from
        return abs(d) < 2048 ? d : d - d.signum() * 4096
    }

    private mutating func steer(to target: Int, extra: Bool, delta: Int) -> Bool {
        let offset = difference(body, target)
        if extra {
            let error = difference(aim, target)
            if abs(error) <= 128 {
                aim = (body + max(-384, min(384, offset))) & 4095
                return true
            }
            // The sign is applied before the arithmetic shift.
            aim = (aim + ((error.signum() * min(4095, 15 * delta)) >> 4)) & 4095
        } else {
            if (linked && key == 592) || abs(offset) < 128 {
                body = target
                aim = target
                return true
            }
            aim = body
            let speed = min(4095, (12 + 3 * updates) * delta)
            body = (body + ((offset.signum() * speed) >> 4)) & 4095
        }
        return false
    }

    // Player_UpperBodyMainUpdate reads the previous key. Only then does
    // Player_AnimUpdate run the blend (100/s) or advance the active row.
    mutating func step(target: Int?, extra: Bool, delta: Int) {
        guard delta > 0, stage != .lost, stage != .fire else { return }
        if stage == .attack {
            if key == 594 {
                stage = .fire
            } else {
                time += 100 * delta
                if time >= 4096 { key = 594 }
            }
            return
        }
        guard let target else { stage = .lost; return }
        updates += 1
        if stage == .turning, steer(to: target & 4095, extra: extra, delta: delta), key == 592 {
            stage = throughAttack ? .attack : .locked
        }
        if !linked {
            time += 100 * delta
            if time >= 4096 {
                linked = true
                time = 0
                key = 582
            }
        } else {
            time = min(10 * 4096, time + rate * delta)
            key = 582 + (time >> 12)
        }
        if stage == .attack { time = 0 }
    }

    var ready: Bool { stage == .locked && linked && key == 592 }

    mutating func requestAttack() {
        stage = .attack
        time = 0
    }
}
