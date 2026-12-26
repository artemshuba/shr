import SHCore
import SH1Assets
import simd

/// Harry's upper body with a weapon: buttons, phases and animation rows.
///
/// `CombatScene` calls it in the order of the player update: ``stance(locked:prior:)``
/// for the legs, ``update(_:player:field:)`` for the torso, then
/// ``aim(_:_:controls:collision:raiseTrace:rig:enemies:field:)``, which also resolves hits.
struct WeaponController: Sendable {
    var rules: CombatRules
    var ammunition = CombatAmmunition()
    var input = WeaponInput()
    var gas = GasWeapon()
    var slash = WeaponSlash()
    var aim = WeaponAim()
    var action = WeaponAction(.lowered, isEntering: false)
    var track: WeaponTrack?
    private(set) var weapon = Weapon.handgun
    /// The key where the attack was accepted. A switch of target starts from it.
    private(set) var attackEntryKey = 0
    /// The shot skips the lead-in keys of a free shot.
    var firesDirectly = false
    private var drillRow = WeaponTrack.Row.light
    /// The locomotion pose under the weapon, and whether it differs from the legs.
    private var base = PoseSample(frame: 503)
    private var splitBase = false

    var phase: WeaponPhase { action.phase }
    /// Player_CombatAnimUpdate with "Switch": a gun with a target forgets the buttons at every update.
    var forgetsInput: Bool {
        input.switchesAim && !weapon.isMelee && aim.target != nil
            && [.raising, .priming, .firing, .switching].contains(phase)
    }
    var tracking: Bool { phase.tracksTarget }
    var rounds: Int { ammunition[weapon].loaded }
    var overlay: PoseSample? { phase == .lowered ? nil : track?.sample }
    var upper: PoseSample { track?.sample ?? base }
    var torsoPose: PoseSample? { overlay ?? (splitBase ? base : nil) }

    // The animation row and attack number change on separate updates.
    // The drill always uses attack 2, including both angled thrusts.
    var gasAttack: MeleeSweep.Attack? {
        switch weapon {
        case .drill: return .drill
        case .chainsaw:
            let saw = MeleeWeapon.chainsaw
            if phase == .heavy && track?.row == .heavy { return saw.heavy.attack }
            if phase == .followThrough && track?.row == .follow { return saw.follow.attack }
            return saw.light.attack
        default: return nil
        }
    }

    var strike: MeleeSweep.Attack? {
        switch phase {
        case .swing: weapon.melee?.light.attack
        case .heavy: weapon.melee?.heavy.attack
        case .followThrough: weapon.melee?.follow.attack
        default: nil
        }
    }

    /// An attack that passes through what it hits.
    var slashAttack: MeleeSweep.Attack? { gasAttack ?? strike.flatMap { $0.isSlash ? $0 : nil } }

    private var swingRow: WeaponTrack.Row {
        if weapon == .drill { return drillRow }
        return phase == .heavy ? .heavy : phase == .followThrough ? .follow : .light
    }

    init(rules: CombatRules) {
        self.rules = rules
    }

    // MARK: - Phases

    mutating func enter(_ next: WeaponPhase) {
        action = WeaponAction(next, raisesWarm: next == .raising && weapon.isGasPowered && gas.powered)
        if next == .lowering || next == .lowered { slash = WeaponSlash() }
        // The empty trigger requests a reload only. A shot after the
        // transfer requires a held button or a new press.
        if next == .reload { input.trigger.consume() }
        if next != .firing && next != .priming { aim.time = 0 }
    }

    /// Releases all buttons, for example when the window loses focus.
    mutating func releaseInput() {
        if action.turn != nil { enter(.lowering) }
        input.release()
        action.chains = false
    }

    /// Drops the weapon for a full-body action of Harry's.
    mutating func interrupt() {
        enter(.lowered)
        track = nil
        splitBase = false
        input.interrupt()
        aim.flex = PlayerFlex()
        aim.origin = nil
        aim.target = nil
    }

    // MARK: - Legs

    /// Player input 8686–8711 uses the incoming isAiming flag.
    /// Braced weapons still permit left/right turning.
    ///
    /// `steps` replaces the original directions around a target that Harry keeps facing.
    mutating func locomotion(_ controls: Set<Control>, steps: Set<Control>? = nil) -> Set<Control> {
        var input = steps ?? (tracking && aim.target != nil ? controls.subtracting([.left, .right]) : controls)
        if weapon == .drill && tracking && (!phase.isSwing || action.isEntering) {
            drillRow = controls.contains(.forward) ? .drillUp : controls.contains(.backward) ? .drillDown : .light
        }
        if (weapon == .rifle || weapon == .hammer || weapon == .katana || weapon == .drill)
            && (tracking || phase == .reload)
        {
            input.subtract([.forward, .backward, .stepLeft, .stepRight])
        }
        return input
    }

    // The lower controller runs first, before an attack changes the
    // upper state. If moving, the motor keeps its own locomotion row.
    func stance(prior: WeaponTrack?) -> PlayerMotor.Stance {
        let locked = tracking && aim.target != nil
        let stride = strideRow(locked: locked, prior: prior)
        let row = stride ?? lowerRow(locked: locked, prior: prior)
        let takesTorso = row == .follow || (stride != nil && stride != .ready)
        let restart =
            action.isEntering && (phase == .priming || phase == .swing || phase == .heavy || phase == .reload)
        return PlayerMotor.Stance(
            weapon: weapon, phase: phase, locked: locked, lowerRow: row,
            upperLinked: track?.linking != true, restart: restart,
            follow: takesTorso ? track : nil, upperKey: track?.key, forgetsInput: forgetsInput)
    }

    /// Keeps the pose of the legs as the base of the torso.
    mutating func follow(_ motor: PlayerMotor?, sample: PoseSample) {
        base = motor?.torso.sample ?? sample
        guard let motor else { return }

        splitBase =
            motor.legs.weaponTrack == nil
            && (motor.torso.status != motor.legs.status || motor.torso.time != motor.legs.time
                || motor.torso.alpha != motor.legs.alpha)
    }

    /// Player_LowerBodyUpdate 5514–5540 and 6402–6430. Harry has walked into a stop while the torso swings. His legs
    /// get ready first. Without a target, they then take over the pose of the torso.
    /// - Returns: Nil for legs that began the swing with the torso.
    private func strideRow(locked: Bool, prior: WeaponTrack?) -> WeaponTrack.Row? {
        guard phase.isSwing, !action.isEntering, weapon.isMelee, !weapon.stopsToStrike, weapon != .chainsaw,
            prior == nil || prior?.row == .ready
        else { return nil }

        return !locked && prior?.finished == true && track?.linking == false ? track?.row : .ready
    }

    private func lowerRow(locked: Bool, prior: WeaponTrack?) -> WeaponTrack.Row? {
        switch phase {
        case .lowered: return nil
        case .raising: return action.raisesWarm ? .warm : locked ? .locked : weapon.freeRaise
        case .aiming:
            if !weapon.isMelee && !locked && (track?.row == .freeShot || (weapon == .rifle && track?.row == .shot)) {
                return .recover
            }
            return prior?.row ?? .ready
        case .lowering: return .lower
        case .priming, .firing: return firesDirectly ? .shot : .freeShot
        case .switching: return action.turn?.stage == .attack ? .shot : prior?.row ?? .ready
        case .reload: return .reload
        case .swing:
            // Player_LowerBodyUpdate 6438–6460. The tap bit normally
            // lasts into the next poll. When it drops, the saw legs
            // wait for the torso to enter status 63.
            if weapon == .chainsaw && action.isEntering && !input.trigger.shooting { return prior?.row ?? .ready }
            return swingRow
        case .followThrough: return track?.row == .follow && track?.linking == false ? .follow : .light
        case .heavy: return .heavy
        }
    }

    // MARK: - Torso

    /// Process the incoming animation before accepting a new action. A phase
    /// that consumes this tick returns without polling the trigger again.
    mutating func update(_ step: CombatStep, player: inout TownPlayer, field: inout CombatField) {
        accrueAimTime(step)
        let entering = action.isEntering
        // PlayerFlag_Unk11 depends on the incoming, unlocked Aim row.
        // On the tick finishing AimStart, that branch has not run yet.
        let aimedAttack = phase == .aiming && aim.target == nil && track?.canFireDirectly == true
        action.isEntering = false

        guard advancePhase(step, entering: entering, aimedAttack: aimedAttack, field: &field) else { return }

        equipSelection(player: &player)
        acceptInput(aimedAttack: aimedAttack)
    }

    /// The incoming upper state owns this delta. The first shot keeps
    /// accruing through the link and recoil. The final key clears it.
    private mutating func accrueAimTime(_ step: CombatStep) {
        guard aim.target != nil else { return }

        switch phase {
        case .aiming, .priming, .firing: aim.time += step.delta
        case .switching where action.turn?.stage == .attack: aim.time += step.control
        default: break
        }
    }

    /// Controls read the incoming key. A change of state selects a link on the
    /// next player update, then both masks advance. Returns whether the phase
    /// accepts input on this update.
    private mutating func advancePhase(
        _ step: CombatStep, entering: Bool, aimedAttack: Bool, field: inout CombatField
    ) -> Bool {
        switch phase {
        case .lowered:
            track = nil
            return true
        case .raising: return advanceRaisePose(step, field: &field)
        case .switching: return false
        case .priming:
            advancePriming(step, entering: entering)
            return false
        case .firing:
            if track?.finished == true { enter(.aiming) } else { track?.advance(step.delta) }
            return false
        case .swing, .followThrough, .heavy:
            advanceSwing(step, restart: entering, field: &field)
            return false
        case .aiming:
            advanceAimPose(step, aimedAttack: aimedAttack)
            return true
        case .reload: return advanceReload(step, field: &field)
        case .lowering: return advanceLowering(step)
        }
    }

    private mutating func advanceRaisePose(_ step: CombatStep, field: inout CombatField) -> Bool {
        let warm = action.raisesWarm
        let row: WeaponTrack.Row = warm ? .warm : aim.target == nil ? weapon.freeRaise : .locked
        if weapon.isGasPowered && !warm && track?.startsMotor == true && !gas.powered {
            gas.start(weapon)
            field.noise = 64
        }
        guard track?.row == row && track?.finished == true,
            aim.target == nil || action.raise?.aligned == true
        else {
            play(row, delta: step.delta)
            return false
        }

        if weapon.isGasPowered && !warm { gas.finishStart() }
        enter(.aiming)
        return true
    }

    /// Unk36 can include lead-in frames. Both paths use the incoming Unk30
    /// start as the shot window.
    private mutating func advancePriming(_ step: CombatStep, entering: Bool) {
        let row: WeaponTrack.Row = firesDirectly ? .shot : .freeShot
        if !entering, track?.row == row, track?.linking == false, upper.frame >= weapon.shotKey {
            fire(delta: step.delta)
        } else {
            play(row, delta: step.delta, restart: entering)
        }
    }

    private mutating func advanceReload(_ step: CombatStep, field: inout CombatField) -> Bool {
        if let track, track.row == .reload, let gun = weapon.gun, !action.playedReload,
            upper.frame >= track.start + gun.reloadOffset
        {
            field.play(.reload(weapon), volume: 128)
            field.noise = 32
            action.playedReload = true
        }
        guard track?.row == .reload && track?.finished == true else {
            play(.reload, delta: step.delta)
            return false
        }

        ammunition.refill(weapon)
        track = WeaponTrack(.ready, weapon: weapon, key: WeaponTrack.reloadReturnKey)
        track?.seek(WeaponTrack.reloadReturnKey)
        track?.advance(step.delta)
        aim.target = nil
        enter(.aiming)
        return true
    }

    /// A new weapon cuts the lowering short.
    private mutating func advanceLowering(_ step: CombatStep) -> Bool {
        guard input.selection != nil || track?.row == .lower && track?.finished == true else {
            play(.lower, delta: step.delta)
            return false
        }

        track?.advance(step.delta)
        enter(.lowered)
        return input.selection != nil
    }

    private mutating func advanceSwing(_ step: CombatStep, restart: Bool, field: inout CombatField) {
        let row = swingRow
        if weapon.isGasPowered && gas.powered { field.noise = 64 }
        if !restart, let track, track.row == row, !track.linking {
            let key = track.key
            let window = weapon.melee?.chain ?? 0..<0
            if phase == .swing && input.trigger.pulse != nil && window.contains(key) { action.chains = true }
            if phase == .swing && action.chains && key >= window.upperBound {
                enter(.followThrough)
                play(.follow, delta: step.delta)
                action.isEntering = false
                return
            }
            if track.finished {
                let ready = weapon.melee?.ready.keys.upperBound ?? 583
                self.track = WeaponTrack(.ready, weapon: weapon, key: ready)
                self.track?.seek(ready)
                enter(.aiming)
                return
            }
            swing(at: key - track.start, field: &field)
        }
        play(row, delta: step.delta, restart: restart)
    }

    /// The incoming key requests the attack once. From then on its checks follow the clock of the animation.
    private mutating func swing(at offset: Int, field: inout CombatField) {
        guard !action.hasSwung, !gas.powered, let attack = gasAttack ?? strike, attack.window.contains(offset) else {
            return
        }

        action.hasSwung = true
        if attack.isSlash { slash.request() }
        guard !weapon.isGasPowered else { return }

        field.noise = 64
        field.play(.attack(weapon), volume: 128)
    }

    private mutating func advanceAimPose(_ step: CombatStep, aimedAttack: Bool) {
        if weapon.isGasPowered {
            aim.target = nil
            if gas.powered {
                play(.running, delta: step.delta)
            } else {
                // With no power the old controller resets to the
                // beginning of the cold row until the tool is lowered.
                track = WeaponTrack(.ready, weapon: weapon, key: WeaponTrack.firstKey)
                track?.seek(WeaponTrack.firstKey)
            }
        }
        if aim.target == nil && !weapon.isMelee && !(aimedAttack && input.trigger.requested)
            && (track?.row == .freeShot || track?.row == .recover || (track?.row == .change && weapon != .rifle)
                || track?.row == .locked || track?.row == .shot)
        {
            play(.recover, delta: step.delta)
        }
    }

    /// Puts another weapon in Harry's hands at once.
    mutating func hold(_ next: Weapon) {
        gas = GasWeapon()
        weapon = next
        // A retained firearm lock cannot drive a melee raise.
        // The new equipment performs its own search below.
        aim.origin = nil
        aim.flex = PlayerFlex()
        aim.take(nil)
        track = nil
        input.dropAim()
        enter(.lowered)
    }

    private mutating func equipSelection(player: inout TownPlayer) {
        guard let selection = input.takeSelection(replacing: weapon) else { return }

        player.releaseWeapon()
        base = player.motor?.torso.sample ?? player.sample
        hold(selection)
    }

    private mutating func acceptInput(aimedAttack: Bool) {
        guard let next = input.nextPhase(phase, weapon: weapon, track: track, ammunition: ammunition) else { return }

        if next == .raising { ammunition.refill(weapon) }
        if next == .priming {
            attackEntryKey = upper.frame
            firesDirectly = aimedAttack
        }
        enter(next)
    }

    mutating func play(_ row: WeaponTrack.Row, delta: Int, restart: Bool = false) {
        if track?.row != row || restart {
            track = WeaponTrack(row, weapon: weapon, key: upper.frame, alpha: track?.alpha ?? 0)
        }
        track?.advance(delta)
    }

    mutating func fire(delta: Int) {
        enter(.firing)
        // Player_CombatAnimUpdate jumps an empty gun to the final key minus three.
        if rounds == 0, let end = track?.end { track?.seek(end - 3) }
        track?.advance(delta)
    }
}
