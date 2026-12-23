import SHCore
import SH1Assets

/// An entry in HARRY_WEAPON_ANIM_INFOS. Row numbers are local to the
/// equipped bank. Even statuses link from the current key, odd ones play.
struct WeaponTrack: Sendable {
    enum Row: Sendable {
        case ready, locked, change, shot, freeShot, reload, recover, lower
        case light, follow, heavy, warm, running, drillUp, drillDown
    }
    // The base HERO bank occupies 0...567. Status 56 links into the
    // first weapon row and 57 plays it. Other rows can still be linking.
    static let firstKey = HeroAnimation.firstWeaponKey
    static let readyStatus = 57
    static let firstActionLink = readyStatus + 1
    static let reloadReturnKey = 588

    var canFireDirectly: Bool {
        // PlayerFlag_Unk11 excludes the initial raise and the recovery row.
        finished && status != Self.readyStatus && status != Self.recoveryStatus
    }

    var showsBeam: Bool {
        // The beam appears at the final raise key and stays on across links.
        weapon == .blaster && status >= Self.readyStatus && key >= weapon.lockKey
    }

    var startsMotor: Bool {
        guard status == Self.readyStatus else { return false }
        switch weapon {
        case .chainsaw: return key >= 573
        case .drill: return key >= 577
        default: return false
        }
    }

    private static let recoveryStatus = 69

    let row: Row
    let weapon: Weapon
    private(set) var key, time, alpha: Int
    private(set) var linking = true

    init(_ row: Row, weapon: Weapon, key: Int, alpha: Int = 0) {
        self.row = row
        self.weapon = weapon
        self.key = key
        self.time = key * 4096
        self.alpha = alpha
    }

    // PAL bank rows, in column order: active status, first key, last
    // key and signed keys per second. Reverse clips count down.
    private var clip: (active: Int, start: Int, end: Int, rate: Int) {
        // The drill selects an animation by direction. All three use
        // attack 2. Unlike the chainsaw it has no hold or combo selector.
        if weapon == .drill {
            return switch row {
            case .ready: (Self.readyStatus, 568, 583, 18)
            case .light: (59, 584, 597, 24)
            case .drillUp: (61, 598, 611, 20)
            case .drillDown: (63, 612, 625, 22)
            case .lower: (65, 636, 626, -25)
            case .warm: (67, 626, 636, 23)
            case .running: (69, 637, 640, 24)
            default: preconditionFailure("Invalid rock drill row")
            }
        }
        if weapon == .chainsaw {
            if row == .warm { return (67, 638, 649, 24) }
            if row == .running { return (69, 650, 655, 20) }
        }
        if let melee = weapon.melee {
            let (status, motion): (Int, MeleeWeapon.Clip) =
                switch row {
                case .ready: (Self.readyStatus, melee.ready)
                case .heavy: (59, melee.heavy.clip)
                case .follow: (61, melee.follow.clip)
                case .light: (63, melee.light.clip)
                case .lower: (65, melee.lower)
                default: preconditionFailure("Firearm row requested for a melee weapon")
                }
            let keys = motion.keys
            return motion.rate < 0
                ? (status, keys.upperBound, keys.lowerBound, motion.rate)
                : (status, keys.lowerBound, keys.upperBound, motion.rate)
        }
        let handgun = weapon == .handgun
        return switch row {
        // Rows 132...149. The free shot has one lead-in key.
        case .ready where weapon == .blaster: (Self.readyStatus, 568, 574, 24)
        case .locked where weapon == .blaster: (65, 568, 574, 24)
        case .change where weapon == .blaster: (59, 574, 574, 20)
        case .shot where weapon == .blaster: (61, 575, 579, 20)
        case .freeShot where weapon == .blaster: (73, 574, 579, 20)
        case .reload where weapon == .blaster: (63, 568, 568, 17)
        case .recover where weapon == .blaster: (Self.recoveryStatus, 574, 574, -20)
        case .lower where weapon == .blaster: (67, 574, 568, -20)
        // HARRY_WEAPON_ANIM_INFOS 96...113. Free raising uses
        // Unk29. HandgunAim is still selected on return from reload.
        case .ready where weapon == .rifle: (Self.readyStatus, 568, 587, 35)
        case .locked where weapon == .rifle: (65, 588, 597, 25)
        case .change where weapon == .rifle: (59, 588, 597, 25)
        case .shot where weapon == .rifle: (61, 598, 607, 16)
        case .freeShot where weapon == .rifle: (73, 598, 607, 16)
        case .reload where weapon == .rifle: (63, 608, 642, 20)
        case .recover where weapon == .rifle: (Self.recoveryStatus, 597, 597, -30)
        case .lower where weapon == .rifle: (67, 597, 588, -30)
        case .ready: (Self.readyStatus, 570, 579, handgun ? 35 : 40)
        case .locked: (65, 570, 592, 60)
        case .change: (59, 582, 592, handgun ? 40 : 30)
        case .shot: (61, 594, 604, handgun ? 25 : 22)
        case .freeShot: (73, 582, 604, handgun ? 25 : 22)
        case .reload: (63, 605, handgun ? 658 : 641, handgun ? 30 : 17)
        case .recover: (Self.recoveryStatus, 592, 580, handgun ? -35 : -40)
        case .lower: (67, 579, 570, handgun ? -35 : -40)
        case .light, .follow, .heavy, .warm, .running, .drillUp, .drillDown:
            preconditionFailure("Melee row requested for a firearm")
        }
    }

    var start: Int { clip.start }
    var end: Int { clip.end }
    var status: Int { clip.active - (linking ? 1 : 0) }
    var finished: Bool { !linking && row != .running && key == end }
    var sample: PoseSample {
        if linking { return PoseSample(frame: key, next: start, fraction: Float(alpha) / 4096) }
        let next = row == .running && key == end ? start : min(max(start, end), key + 1)
        return PoseSample(frame: key, next: next, fraction: Float(time & 4095) / 4096)
    }

    mutating func seek(_ frame: Int) {
        key = frame
        time = frame * 4096
        alpha = 0
        linking = false
    }

    mutating func advance(_ delta: Int) {
        guard delta > 0 else { return }
        if linking {
            alpha += 100 * delta
            time = (alpha >= 2048 ? start : key) * 4096
            if alpha >= 4096 { seek(start) }
        } else {
            time += clip.rate * delta
            if row == .running {
                let loop = (end - start + 1) * 4096
                time = start * 4096 + (time - start * 4096) % loop
            } else {
                time = max(min(start, end) * 4096, min(max(start, end) * 4096, time))
            }
            key = time >> 12
        }
    }
}
