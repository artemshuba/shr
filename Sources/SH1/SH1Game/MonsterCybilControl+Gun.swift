import SH1Assets

/// func_800D9AB4, the first phase. Cybil shoots from afar, hits with the pistol, and rides a horse when Harry does not
/// see her.
extension MonsterCybilControl {
    /// She has to see Harry for 3 s before she takes aim. Within 4 m she stands still for it.
    private static let patience = 12288, standoff = 16384
    /// She looks for another place after so many frames out of sight. She rides only when Harry is as far as 4 m.
    private static let hiddenFrames = 60, rideDistance = 16384
    /// The horses that she looks at are within 20 m of Harry, and she looks for them half a metre up.
    private static let horseReach = 81920, horseHeight = -2048
    /// The health that ends the phase.
    private static let gunHealth = 2000 * 4096
    /// The keys when the pistol is in her hand, when it points at Harry, and when it shoots.
    private static let drawnKey = 29, aimedKey = 35, shotKeys = 38...40
    /// The last key of the shot. After it she waits 1.5 s and up to a second more.
    private static let shotEnd = 46, shotRest = 6144
    /// She shoots three times at most before she lowers the pistol.
    private static let longBurst = 3
    /// The key when the pistol is gone, and the last one of a motion that runs backward.
    private static let holsteredKey = 209, loweredKey = 204
    /// The keys of the strike that reach out, and its end.
    static let strikeKeys = 170...172, strikeEnd = 191
    /// How long she rides at most, 10 s, and 6 s once she shows on the screen.
    private static let rideTime = 40960, seenRideTime = 24576
    /// She slides off with 0.6 m/s and loses 0.08 m/s on a frame.
    private static let slideSpeed = 2457, slideBrake = 327
    /// The keys of the slide that push her off, counted from its first one.
    private static let pushKeys = 5...6
    /// On the horse the volume that hits test is 0.46 m behind her.
    private static let ridingOffset = -1884
    static let pistolBlow = MeleeSweep.Attack(
        64, 11...14, damage: 15, blood: 0, shock: 1024, range: 0...1638, size: .zero)

    mutating func fightWithGun(_ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom) {
        moveLegsWithGun(view, random: &random)
        if phase == .gun { moveTorsoWithGun(view, grip: grip, random: &random) }
    }

    // MARK: - Legs

    private mutating func moveLegsWithGun(_ view: MonsterCybilView, random: inout CombatRandom) {
        switch lower.act {
        case .walk:
            lower.begin()
            chaseWithGun(view, random: &random)
        case .aim, .shoot, .lower:
            lower.begin()
            speed = 0
        case .strike:
            speed = 0
            lower.begin()
            if lower.key == Self.strikeEnd { lower.turn(to: .walk) }
        case .flinch: flinchLegs()
        case .dismount: slideOff(view)
        case .ride: sit()
        case .reach, .strangle, .letGo: break
        }
    }

    private mutating func chaseWithGun(_ view: MonsterCybilView, random: inout CombatRandom) {
        avoidWalls(view, random: &random)
        if !view.harry.isDead && detour == .none {
            if distance > Self.tooNear { face(view.harry.position) }
            stride()
            if !isSeen {
                speed <<= 1
                if count > Self.hiddenFrames { hide(view, random: &random) }
            }
            guard !hasEnough else { return endGunPhase() }
        } else if detour == .strolls {
            stroll(view, random: &random)
            guard !hasEnough else { return endGunPhase() }
        } else {
            stride()
        }
        way = 0
    }

    private var hasEnough: Bool { shotsLeft <= 0 || health < Self.gunHealth }

    /// Out of sight she gets on a horse or shows up elsewhere.
    private mutating func hide(_ view: MonsterCybilView, random: inout CombatRandom) {
        count = 0
        guard random.rand16(.decision) % 10 > 4 && distance > Self.rideDistance else {
            reappear(view)
            return
        }

        horse = nearestHorse(view)
        if horse >= 0 { turn(to: .ride) }
    }

    /// func_800DB930. The horse closest to Harry that he does not see, or -1.
    private func nearestHorse(_ view: MonsterCybilView) -> Int {
        var nearest = Self.horseReach, choice = -1
        for (index, horse) in assets.horses.enumerated() {
            let seat = SIMD3(
                horse.seat.x + MerryGoRound.center.x, Self.horseHeight, horse.seat.y + MerryGoRound.center.y)
            guard !isOnScreen(seat, view) else { continue }

            let away = Self.length(view.harry.position &- seat)
            if away < nearest {
                nearest = away
                choice = index
            }
        }
        return choice
    }

    private mutating func sit() {
        mount()
        yaw = assets.horses[horse].yaw
        if assets.tracks[.ride].keys.contains(lower.key) {
            offset = [
                (CombatAngles.sine(yaw) * Self.ridingOffset) >> 12,
                (CombatAngles.sine(yaw + 1024) * Self.ridingOffset) >> 12,
            ]
        }
        lower.begin()
        speed = 0
    }

    private mutating func slideOff(_ view: MonsterCybilView) {
        let keys = assets.tracks[.dismount].keys
        lower.begin(.dismount, time: keys.upperBound << 12)
        speed = max(speed - (speed == 0 ? 0 : Self.slideBrake), 0)
        if Self.pushKeys.contains(lower.key - keys.lowerBound) { speed = Self.slideSpeed }
        fall(view.step)
        yaw = assets.horses[horse].yaw
        if lower.key == keys.lowerBound { lower.turn(to: .walk) }
    }

    // MARK: - Upper half

    private mutating func moveTorsoWithGun(
        _ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom
    ) {
        switch upper.act {
        case .walk:
            upper.begin()
            followLegs()
            chooseWithGun(view)
        case .aim: aim(view, grip: grip, random: &random)
        case .shoot: shootAndWait(view, grip: grip, random: &random)
        case .strike:
            strikeOut(Self.pistolBlow, view, grip: grip, random: &random)
            if upper.key == Self.strikeEnd {
                upper.turn(to: .walk)
                hasSounded = false
            }
        case .flinch:
            flinchTorso()
            if upper.key == assets.tracks[.flinch].keys.upperBound && isRiding {
                turn(to: .dismount)
                offset = .zero
            }
        case .lower: lowerPistol()
        case .dismount:
            let keys = assets.tracks[.dismount].keys
            upper.begin(.dismount, time: keys.upperBound << 12)
            if upper.key == keys.lowerBound { upper.turn(to: .walk) }
        case .ride: rideOn(view)
        case .reach, .strangle, .letGo: break
        }
    }

    private mutating func chooseWithGun(_ view: MonsterCybilView) {
        guard !view.harry.isDead && detour == .none else { return }

        if distance < Self.near && view.harry.fall != .lies && view.harry.fall != .rises {
            turn(to: .strike)
        } else if seenTime >= Self.patience && (view.harry.fall == .lies || !isShotBlocked(view)) {
            if distance <= Self.standoff { lower.turn(to: .aim) }
            upper.turn(to: .aim)
        }
    }

    /// func_800DB81C
    private func isShotBlocked(_ view: MonsterCybilView) -> Bool {
        let range = Self.shot.range.upperBound, planar = (range * CombatAngles.sine(arm)) >> 12
        return view.trace(
            hand,
            [
                (planar * CombatAngles.sine(yaw)) >> 12, (range * CombatAngles.sine(arm + 1024)) >> 12,
                (planar * CombatAngles.sine(yaw + 1024)) >> 12,
            ]) == .wall
    }

    private mutating func aim(_ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom) {
        if upper.isNew {
            time = 0
            aimPause = random.rand16(.decision) % 4096
            upper.begin()
        }
        face(view.harry.position)
        time += view.step.control
        hand = grip
        if upper.key >= Self.drawnKey { holdPistol(true) }
        guard upper.key == Self.aimedKey && aimPause < time else { return }

        if isSeen && !view.harry.isProtected {
            burst = 0
            upper.turn(to: .shoot)
            if lower.act == .aim { lower.turn(to: .shoot) }
        } else {
            giveUp()
        }
    }

    private mutating func shootAndWait(_ view: MonsterCybilView, grip: SIMD3<Int>, random: inout CombatRandom) {
        if upper.isNew {
            time = 0
            seenTime = 0
            shotsLeft -= 1
            burst += 1
            shotPause = random.rand16(.decision) % 4096
        }
        hand = grip
        if Self.shotKeys.contains(upper.key) && !hasHit {
            events.append(.flash(pitch: arm, yaw: yaw))
            shoot(view, random: &random)
            if isHarryStruck {
                hasHit = true
                detour = .strolls
            }
        } else {
            lowerGuard()
        }
        if upper.key >= Self.shotKeys.upperBound { face(view.harry.position) }
        time += view.step.control
        upper.begin()

        guard lower.playback.active && upper.key == Self.shotEnd else { return }

        if !isSeen || shotsLeft == 0 || burst == Self.longBurst || hasHit || isShotBlocked(view) {
            hasHit = false
            giveUp()
        } else if shotPause + Self.shotRest < time {
            upper.turn(to: .shoot)
            time = 0
            if lower.act == .shoot { lower.turn(to: .shoot) }
        }
    }

    private mutating func giveUp() {
        upper.turn(to: .lower)
        if lower.act != .walk { lower.turn(to: .lower) }
    }

    private mutating func lowerPistol() {
        upper.begin()
        if upper.playback.active && upper.key < Self.holsteredKey { holdPistol(false) }
        if upper.plays(.lower) && upper.key == Self.loweredKey {
            upper.turn(to: .walk)
            if lower.act == .lower { lower.turn(to: .walk) }
        }
    }

    private mutating func rideOn(_ view: MonsterCybilView) {
        time += view.step.control
        if lower.isNew { play(.cybilRide) }
        upper.begin()
        if time >= Self.rideTime || seenTime >= Self.seenRideTime {
            turn(to: .dismount)
            time = 0
        }
    }
}
