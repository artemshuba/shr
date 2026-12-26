import SHCore
import SH1Assets
import simd

/// MAP0_S00 +0x54 / +0x5C. A shared, rotating particle array and a
/// separate ordered list of splats that can claim replacement slots.
package struct CombatEffects: Sendable {
    package struct Flash: Sendable {
        package var muzzle: SIMD3<Float>
        let yaw, pitch: Int
        package let weapon: Weapon
        var duration: Int { weapon == .rifle ? 0xa3 : 0xcc }
        package let mirrored: Bool
        let roll: Int
        /// The slot of the enemy that has shot, or nil for Harry.
        var owner: Int?
        var elapsed = 0

        /// The middle of the drawn strips, where the light comes from.
        package var center: SIMD3<Float> {
            let corners = (0..<6).flatMap(strip)
            return corners.reduce(.zero, +) / Float(corners.count)
        }
        /// Falls from 1 to 0 over the time the flash is drawn. The original draws it at a constant brightness.
        package var brightness: Float {
            let age = min(1, Float(elapsed) / Float(duration))
            return 1 - age * age
        }

        /// The way of a barrel, as a unit vector. The strips lie around it.
        static func direction(yaw: Int, pitch: Int) -> SIMD3<Float> {
            simd_normalize(CombatBone.rotation(pitch: pitch - 1024, yaw: yaw, roll: 0).point([0, 0, 4096]).rendered)
        }

        // func_80063A50. Rotate each strip in Q12, then truncate the
        // four corners to Q8 independently before camera projection.
        package func strip(_ i: Int) -> [SIMD3<Float>] {
            let angle = roll + i * 4096 / 6
            let (cone, length, width) =
                switch weapon {
                case .rifle: (0xc0, 0x2e1, 0x51)
                case .shotgun: (0x180, 0x28f, 0xcc)
                default: (0x100, 0x333, 0xa3)
                }
            let x = pitch + ((cone * CombatAngles.sine(angle + 1024)) >> 12) - 1024
            let y = yaw + ((cone * CombatAngles.sine(angle)) >> 12)
            let matrix = CombatBone.rotation(pitch: x, yaw: y, roll: angle)
            return (0..<4).map { j in
                let v = matrix.point([j & 1 == 0 ? -width : width, 0, j < 2 ? length : 0])
                return muzzle + ((v &>> 4) &<< 4).rendered
            }
        }
    }

    package struct Sprite: Sendable {
        var position: ParticlePoint
        let pattern, size, anchor: Int
        var elapsed: Int
        var travel = 0
        var sample = 0
        var expansion = 0
        var rifleSmoke = false
        var blood: BloodSource = .harry
        var palette = 0
        /// Whether it is no blood, but what Harry pours over Cybil.
        package var isLiquid = false
        /// How much closer than it is the ordering table takes the blood, metres. The wings of the Floatstinger would
        /// hide its own.
        package var pull: Float { (blood == .floatstinger ? 96 : isLiquid ? 33 : 32) / 256 }
        /// How many times faster than blood it goes.
        fileprivate var pace: Int { isLiquid ? 2 : 1 }
        var smokeDuration: Int { rifleSmoke ? 1433 : 1638 }
        var driftDelay: Int { rifleSmoke ? 163 : 204 }

        package var point: SIMD3<Float> { position.rendered }
        package var smoke: Bool { anchor == -1 }
        package var column: Int { smoke ? 7 : 2 + (pattern & 7) }
        package var row: Int { smoke ? 5 + size : min(7, sample / 327) }
        package var radius: Float {
            if smoke { return Float((expansion >> 6) + 16) / 256 }
            return Float(size * (pattern < 3 ? 4 : 3) + sample * 2 / 327) / 256
        }
        package var intensity: Int {
            if smoke {
                let life = smokeDuration
                return sample < life >> 3 ? min(128, 48 + sample * 512 / life) : max(0, 120 - sample * 120 / life)
            }
            return max(0, 255 - sample * 16 / 327)
        }
        package var opacity: Float { Float(intensity) / (smoke ? 128 : 255) }
    }

    private enum Particle: Sendable {
        case empty, flash(Flash), sprite(Sprite), drop(Drop), stain(Stain), pool(Pool), drool(DroolDrop)
        case acid(AcidStream), spray(AcidSpray)
    }

    private struct Anchor: Sendable {
        var flags = 0
        var owner = 0
        var point = ParticlePoint.zero
        var shift = ParticlePoint.zero
    }

    /// What the options make of red blood. It counts for the blood that comes from now on.
    var bloodColor = GameOptions.BloodColor.normal

    /// How large a drop of the Aglaophotis or of the blood in a scene is, in Q8 metres.
    private static let dropSize = 16
    /// How many drops of blood a scene spills at once.
    private static let leakDrops = 3
    /// The kind of blood in func_8005F55C whose color no option changes.
    private static let plainKind = 15

    private var slots = Array(repeating: Particle.empty, count: 200)
    private var cursor = 0
    private var anchors = Array(repeating: Anchor(), count: 24)
    private(set) var splats = Array(repeating: -1, count: 150)
    private(set) var activeCount = 0

    // Packets for the most recent simulation tick. A landing or final
    // smoke packet can outlive a slot or enter the list one tick later.
    package internal(set) var beam: BlasterBeam?
    package internal(set) var starterCord: StarterCord?
    private var oddMotorPoll = false

    // sysStateStepData[1] advances only on powered updates. Use the
    // same PAL polls as the actor controller in the native 120 Hz loop.
    mutating func emitsExhaust(powered: Bool, speed: Int, control: Int) -> Bool {
        guard powered && control > 0 else { return false }
        oddMotorPoll.toggle()
        return speed >= 13000 || oddMotorPoll
    }

    /// The flashes of the last update, the oldest slot first.
    package private(set) var flashes: [Flash] = []
    package var flash: Flash? { flashes.last }
    /// The shots and the exhaust behind the flash and the smoke, whether or not a slot was free for them.
    package private(set) var discharges = Discharges()
    /// The hits behind the blood, whether or not a slot was free for it.
    package private(set) var wounds = Wounds()
    /// Whether the last update drew a new flash. The original lights the world with it on the next frame.
    private(set) var fired = false
    package private(set) var sprites: [Sprite] = []
    package private(set) var stains: [Stain] = []
    package private(set) var pools: [Pool] = []
    package private(set) var drool: [DroolDrop] = []
    /// The threads in the jaws of the Split Head. It sets them on each of its updates.
    package internal(set) var strands: [DroolStrand] = []
    /// Where drops of drool have hit the floor in the last update.
    private(set) var splashes: [SIMD3<Float>] = []
    /// The drops of the streams of acid.
    package internal(set) var acid: [AcidStream.Drop] = []
    package private(set) var spray: [AcidSpray] = []
    /// The acid that has reached Harry in the last update.
    private(set) var burns: [AcidStream] = []
    /// The smoke of the parasite. The scene with it sets it on each of its updates.
    package internal(set) var fumes: [ParasiteFumes.Puff] = []
    /// What the Twinfeeler has done to the floor. It sets this on each of its updates.
    package internal(set) var ground: TwinfeelerGround?

    /// Whether a stream of acid is in the air.
    var hasAcid: Bool {
        slots.contains { if case .acid = $0 { true } else { false } }
    }

    private mutating func freeSlot() -> Int? {
        guard activeCount < slots.count else { return nil }
        for _ in slots.indices {
            if cursor == slots.count { cursor = 0 }
            let slot = cursor
            cursor += 1
            if case .empty = slots[slot] {
                activeCount += 1
                return slot
            }
        }
        return nil
    }

    /// func_8005E70C. Nothing but acid and the pools of the map stays.
    mutating func clearBlood() {
        for slot in slots.indices {
            switch slots[slot] {
            case .empty, .acid, .spray: break
            case .pool(let pool) where pool.isOfMap: break
            default: release(slot)
            }
        }
        discharges.clear()
        wounds.clear()
    }

    private mutating func release(_ i: Int) {
        slots[i] = .empty
        activeCount -= 1
    }

    /// Keeps a flash at the muzzle of Harry, or of the enemy in a slot.
    mutating func follow(_ point: SIMD3<Float>, owner: Int? = nil) {
        guard flashes.contains(where: { $0.owner == owner }) else { return }

        for i in slots.indices {
            guard case .flash(var value) = slots[i], value.owner == owner else { continue }

            value.muzzle = point
            slots[i] = .flash(value)
        }
    }

    /// - Parameter owner: The slot of the enemy that shoots, or nil for Harry.
    mutating func shoot(
        at muzzle: SIMD3<Float>, yaw: Int, pitch: Int, weapon: Weapon, owner: Int? = nil,
        random: inout CombatRandom
    ) {
        discharges.add(.shot(Flash.direction(yaw: yaw, pitch: pitch)), of: weapon, at: muzzle)
        guard let slot = freeSlot() else { return }

        let value = Flash(
            muzzle: muzzle, yaw: yaw, pitch: pitch, weapon: weapon,
            mirrored: random.rand16(.flash) & 1 != 0, roll: random.rand16(.flash) & 1023, owner: owner)
        slots[slot] = .flash(value)
        smoke(at: muzzle, weapon: weapon, random: &random)
    }

    /// The smoke of a motor.
    mutating func exhaust(at pipe: SIMD3<Float>, weapon: Weapon, random: inout CombatRandom) {
        discharges.add(.exhaust, of: weapon, at: pipe)
        smoke(at: pipe, weapon: weapon, random: &random)
    }

    mutating func smoke(at muzzle: SIMD3<Float>, weapon: Weapon, random: inout CombatRandom) {
        for i in 0..<(weapon == .shotgun ? 5 : 3) {
            guard let slot = freeSlot() else { return }
            let p =
                ParticlePoint(particle: muzzle)
                &+ ParticlePoint(
                    random.rand16(.smokeSpawn) % 256 - 128,
                    random.rand16(.smokeSpawn) % 256 - 128,
                    random.rand16(.smokeSpawn) % 256 - 128)
            let tile = i < 3 ? i : random.rand16(.smokeSpawn) % 3
            slots[slot] = .sprite(
                Sprite(
                    position: p, pattern: random.rand16(.smokeSpawn) & 4095, size: tile,
                    anchor: -1, elapsed: 0, rifleSmoke: weapon == .rifle))
        }
    }

    // func_8005F6B0 first scores every entry, including ones behind
    // the camera. Empty entries outrank settled marks. Keep the exact
    // partial selection order because it also orders future random draws.
    private mutating func select(_ count: Int, from focus: SIMD2<Int>, random: inout CombatRandom) -> Int {
        var scores = [Int](repeating: 0, count: splats.count)
        for j in splats.indices {
            let slot = splats[j]
            guard slot >= 0 else {
                scores[j] = .max
                continue
            }
            guard case .stain(let mark) = slots[slot], mark.phase == .settled else { continue }
            let distance = mark.distance(from: focus)
            if distance > 80 * 4096 {
                release(slot)
                splats[j] = -1
                scores[j] = .max
            } else {
                scores[j] = distance + (random.rand16(.replacement) & 16383)
            }
        }
        for j in 0..<count where scores[j] != .max {
            for k in (j + 1)..<scores.count where scores[k] > scores[j] {
                scores.swapAt(j, k)
                splats.swapAt(j, k)
                if scores[j] == .max { break }
            }
            if scores[j] == 0 { return j }
        }
        return count
    }

    mutating func hit(
        at point: SIMD3<Float>, size: Int, owner: Int?, blood: BloodSource? = .harry,
        anchor: SIMD3<Float>, bullet: Wounds.Bullet? = nil, sprays: Bool = true, camera: CameraPose,
        surface: (SIMD2<Int>) -> BloodSurface, random: inout CombatRandom
    ) {
        guard let blood else { return }

        let size = blood.size(ofHit: size), palette = blood.palette(in: bloodColor)
        wounds.add(at: point, body: anchor, size: size, blood: blood, bullet: bullet)
        let burst = BloodBurst(size: size, random: &random)
        let source = ParticlePoint(particle: point)
        // The blood of the Split Head does not follow it.
        let owner = blood == .splitHead && owner != -1 ? nil : owner
        let index = owner == nil ? 24 : anchors.firstIndex { $0.flags == 0 } ?? 24
        if index < 24, let owner {
            anchors[index] = Anchor(flags: 1, owner: owner, point: ParticlePoint(particle: anchor))
        }
        for _ in 0..<(sprays ? burst.drops : 0) {
            guard let slot = freeSlot() else { return }
            let p =
                source
                &+ ParticlePoint(
                    random.rand16(.blood) % 512 - 255, random.rand16(.blood) % 512 - 255,
                    random.rand16(.blood) % 512 - 255)
            let pattern = Self.sprayPattern(random: &random)
            slots[slot] = .sprite(
                Sprite(
                    position: p, pattern: pattern, size: 6 * size, anchor: index,
                    elapsed: random.rand16(.blood) & 255, blood: blood, palette: palette))
        }

        guard burst.stains > 0 else { return }

        let accepted = select(burst.stains, from: View(camera).focus, random: &random)
        var added = false
        for j in 0..<accepted {
            let old = splats[j]
            if old >= 0, case .stain(var mark) = slots[old] {
                mark.retire()
                slots[old] = .stain(mark)
                splats[j] = -1
            }
            guard let slot = freeSlot() else { return }
            var p =
                source
                &+ ParticlePoint(
                    random.rand16(.drop) % 2048 - 1023, random.rand16(.drop) % 4096 - 2047,
                    random.rand16(.drop) % 2048 - 1023)
            let floor = surface([p.x, p.z])
            guard floor.acceptsBlood, floor.height >= source.y - 819 else {
                release(slot)
                continue
            }
            p.y = min(p.y, floor.height)
            slots[slot] = .drop(
                Drop(
                    position: p, velocity: -(random.rand16(.drop) & 2048), floor: floor.height,
                    pattern: random.rand16(.drop) & 15, size: 6 + (random.rand16(.drop) & 15),
                    anchor: index, blood: blood, palette: palette))
            splats[j] = slot
            added = true
        }
        if added && index < 24 { anchors[index].flags |= 2 }
    }

    /// func_8005F6B0 with the numbers of `func_800E73B4`: a drop of the Aglaophotis on its way to Cybil. It leaves no
    /// mark on the floor.
    ///
    /// - Parameters:
    ///   - owner: The slot of the enemy that the drop goes with.
    ///   - anchor: Where the body of that enemy is.
    mutating func pour(
        at point: SIMD3<Int>, owner: Int, anchor: SIMD3<Float>, random: inout CombatRandom
    ) {
        let index = anchors.firstIndex { $0.flags == 0 } ?? anchors.count
        if index < anchors.count {
            anchors[index] = Anchor(flags: 1, owner: owner, point: ParticlePoint(particle: anchor))
        }
        guard let slot = freeSlot() else { return }

        slots[slot] = .sprite(
            Sprite(
                position: point, pattern: Self.sprayPattern(random: &random), size: Self.dropSize, anchor: index,
                elapsed: random.rand16(.blood) & 255, isLiquid: true))
    }

    /// The same function in a scene, for the blood of Alessa and for what Harry pours over Cybil. Nobody moves there,
    /// so the drops go with nobody.
    mutating func spill(at place: SIMD3<Float>, isLiquid: Bool, random: inout CombatRandom) {
        for _ in 0..<(isLiquid ? 1 : Self.leakDrops) {
            guard let slot = freeSlot() else { return }

            var point = ParticlePoint(particle: place)
            if !isLiquid {
                point =
                    point
                    &+ ParticlePoint(
                        random.rand16(.blood) % 512 - 255, random.rand16(.blood) % 512 - 255,
                        random.rand16(.blood) % 512 - 255)
            }
            slots[slot] = .sprite(
                Sprite(
                    position: point, pattern: Self.sprayPattern(random: &random), size: Self.dropSize,
                    anchor: anchors.count, elapsed: random.rand16(.blood) & 255, isLiquid: isLiquid))
        }
    }

    /// func_800625F4: particle type 4, a pool on the floor that is there without anybody who bleeds.
    ///
    /// - Parameters:
    ///   - size: Q8 metres from the middle to a side.
    ///   - kind: The number of a ``BloodSource``, or ``plainKind``.
    ///   - isGrown: Whether it has its size at once.
    mutating func pour(
        at place: SIMD3<Float>, size: Int, kind: Int, isGrown: Bool, random: inout CombatRandom
    ) {
        guard let slot = freeSlot() else { return }

        let source = kind == Self.plainKind ? nil : BloodSource(rawValue: kind)
        slots[slot] = .pool(
            Pool(
                slot: slot, position: ParticlePoint(particle: place), pattern: random.rand16(.poolSpawn) & 3,
                palette: source?.palette(in: bloodColor) ?? 0, limit: size, isGrown: isGrown))
    }

    /// The picture of a drop and how it is turned.
    private static func sprayPattern(random: inout CombatRandom) -> Int {
        random.rand16(.blood) & 1 != 0
            ? random.rand16(.blood) % 3 + (random.rand16(.blood) & 7) * 8
            : 3 + (random.rand16(.blood) & 1) + (random.rand16(.blood) & 1) * 8
    }

    // Type 3 shares particle capacity, never the 150 splat handles.
    // The first probe tests only height. Material checks start during growth.
    mutating func spill(
        _ layout: BloodLayout, owner: Int, at p: ParticlePoint, yaw: Int,
        surface: (SIMD2<Int>) -> BloodSurface, random: inout CombatRandom
    ) {
        let sin = CombatAngles.sine(yaw), cos = CombatAngles.sine(yaw + 1024)
        for block in layout.scatter.reversed() {
            guard let slot = freeSlot() else { break }
            let a = random.rand16(.poolSpawn) % block.along + block.start
            let b = random.rand16(.poolSpawn) % block.across + block.left
            let x = p.x + ((a * sin) >> 12) - ((b * cos) >> 12)
            let z = p.z + ((a * cos) >> 12) + ((b * sin) >> 12)
            guard abs(surface([x, z]).height - p.y) <= 614 else {
                release(slot)
                continue
            }
            let size = layout.size + random.rand16(.poolSpawn) % (layout.size >> 2)
            let pattern = random.rand16(.poolSpawn) & 3
            let time = random.rand16(.poolSpawn) & 8191
            slots[slot] = .pool(
                Pool(
                    slot: slot, owner: owner, layout: layout,
                    position: [x, p.y, z], pattern: pattern, palette: layout.source.palette(in: bloodColor),
                    limit: size, time: time))
        }
    }

    private mutating func updateAnchors(delta: Int, center: (Int) -> SIMD3<Float>) {
        let speed = (delta * 5120) >> 12
        for i in anchors.indices {
            if anchors[i].flags == 0 {
                anchors[i].shift = .zero
                continue
            }
            let d = ParticlePoint(particle: center(anchors[i].owner)) &- anchors[i].point
            let shift = ParticlePoint(
                min(speed, max(-speed, d.x)), min(speed, max((-speed) >> 4, d.y)),
                min(speed, max(-speed, d.z)))
            anchors[i].shift = shift
            anchors[i].point &+= shift
        }
    }

    private func movement(_ anchor: Int) -> ParticlePoint {
        anchor == 24 ? .zero : anchors[anchor].shift
    }

    // Game_NpcUpdate precedes func_8005E89C. Iterate by particle slot,
    // including slots allocated by this tick's attacks.
    mutating func advance(
        _ step: CombatStep, camera: CameraPose, player: SIMD3<Float> = .zero, rain: Bool = false,
        ownerCount: Int = .max, range: AcidRange? = nil,
        surface: (SIMD2<Int>) -> BloodSurface, random: inout CombatRandom,
        center: (Int) -> SIMD3<Float>
    ) {
        guard step.delta > 0 else { return }

        discharges.advance(step)
        wounds.advance(step)
        flashes.removeAll(keepingCapacity: true)
        fired = false
        sprites.removeAll(keepingCapacity: true)
        stains.removeAll(keepingCapacity: true)
        pools.removeAll(keepingCapacity: true)
        drool.removeAll(keepingCapacity: true)
        splashes.removeAll(keepingCapacity: true)
        acid.removeAll(keepingCapacity: true)
        spray.removeAll(keepingCapacity: true)
        burns.removeAll(keepingCapacity: true)
        guard activeCount > 0 else { return }
        let eye = View(camera).eye
        updateAnchors(delta: step.delta, center: center)

        for i in slots.indices {
            switch slots[i] {
            case .empty: break
            case .pool(let pool):
                guard pool.isOfMap || pool.owner < ownerCount else {
                    release(i)
                    continue
                }

                advance(pool, in: i, step: step, eye: eye, rain: rain, surface: surface, random: &random)
            case .drop(let drop): advance(drop, in: i, step: step, surface: surface, random: &random)
            case .stain(let mark): advance(mark, in: i, step: step, eye: eye, rain: rain)
            case .flash(let value): advance(value, in: i, step: step)
            case .drool(let drop): advance(drop, in: i, step: step, player: player, surface: surface)
            case .acid(let stream): advance(stream, in: i, step: step, range: range, random: &random)
            case .spray(let drop): advance(drop, in: i, step: step)
            case .sprite(let sprite) where sprite.smoke: advanceSmoke(sprite, in: i, step: step, random: &random)
            case .sprite(let sprite): advanceBlood(sprite, in: i, step: step)
            }
        }

        forgetEmptySplats()
    }

    private mutating func advance(
        _ incoming: Pool, in slot: Int, step: CombatStep, eye: SIMD2<Int>, rain: Bool,
        surface: (SIMD2<Int>) -> BloodSurface, random: inout CombatRandom
    ) {
        var pool = incoming
        if pool.advance(delta: step.delta, eye: eye, rain: rain, surface: surface, random: &random) {
            pools.append(pool)
        }

        slots[slot] = .pool(pool)
    }

    /// Drops fall once per control poll and follow their anchor on every tick.
    private mutating func advance(
        _ incoming: Drop, in slot: Int, step: CombatStep,
        surface: (SIMD2<Int>) -> BloodSurface, random: inout CombatRandom
    ) {
        var drop = incoming
        drop.position &+= movement(drop.anchor)
        guard step.control > 0 else {
            slots[slot] = .drop(drop)
            return
        }

        let gravity = step.control == step.delta ? step.gravityQ12 : (step.control * 40141) >> 12
        guard drop.landed(gravity: gravity) else {
            slots[slot] = .drop(drop)
            return
        }

        if drop.anchor < 24 { anchors[drop.anchor].flags &= ~2 }
        guard drop.supported(surface) else {
            release(slot)
            return
        }

        slots[slot] = .stain(
            Stain(
                slot: slot, position: drop.position, pattern: drop.pattern,
                size: drop.size, time: random.rand16(.landing) & 255, blood: drop.blood,
                palette: drop.palette))
    }

    private mutating func advance(
        _ incoming: Stain, in slot: Int, step: CombatStep, eye: SIMD2<Int>, rain: Bool
    ) {
        var mark = incoming
        switch mark.advance(delta: step.delta, rain: rain, eye: eye) {
        case .draw:
            stains.append(mark)
            slots[slot] = .stain(mark)
        case .hidden: slots[slot] = .stain(mark)
        case .remove: release(slot)
        }
    }

    /// Particle_DroolSpawn
    mutating func drip(_ drop: SplitHeadDrool.Drop, random: inout CombatRandom) {
        guard let slot = freeSlot() else { return }

        slots[slot] = .drool(DroolDrop(drop, random: &random))
    }

    /// The last picture is drawn even when the update clears the slot.
    private mutating func advance(
        _ incoming: DroolDrop, in slot: Int, step: CombatStep, player: SIMD3<Float>,
        surface: (SIMD2<Int>) -> BloodSurface
    ) {
        var drop = incoming
        let event = drop.advance(step, surface: surface)
        if drop.isVisible(from: player) { drool.append(drop) }
        switch event {
        case .none: slots[slot] = .drool(drop)
        case .lands:
            splashes.append(drop.point)
            slots[slot] = .drool(drop)
        case .ends: release(slot)
        }
    }

    /// Particle_AcidSpawn
    mutating func throwAcid(
        _ kind: AcidStream.Kind, from start: SIMD3<Int>, to end: SIMD3<Int>, owner: Int, difficulty: CombatDifficulty
    ) {
        guard let slot = freeSlot() else { return }

        slots[slot] = .acid(AcidStream(kind, from: start, to: end, owner: owner, difficulty: difficulty))
    }

    private mutating func advance(
        _ incoming: AcidStream, in slot: Int, step: CombatStep, range: AcidRange?, random: inout CombatRandom
    ) {
        guard let range else { return release(slot) }

        var stream = incoming
        let event = stream.advance(
            step.delta, light: range.light, camera: range.camera, floor: range.floor, trace: range.first)
        acid += stream.drops
        slots[slot] = .acid(stream)
        switch event {
        case .none: break
        case .burns(let point):
            burns.append(stream)
            sprinkle(at: point, isOnHarry: true, random: &random)
            sprinkle(at: stream.position, isOnHarry: true, random: &random)
        case .splashes: sprinkle(at: stream.position, isOnHarry: false, random: &random)
        case .ends: release(slot)
        }
    }

    private mutating func sprinkle(at point: SIMD3<Int>, isOnHarry: Bool, random: inout CombatRandom) {
        for _ in 0..<AcidSpray.count {
            guard let slot = freeSlot() else { return }

            slots[slot] = .spray(AcidSpray(at: point, isOnHarry: isOnHarry, random: &random))
        }
    }

    private mutating func advance(_ incoming: AcidSpray, in slot: Int, step: CombatStep) {
        var drop = incoming
        guard drop.advance(step.delta) else { return release(slot) }

        spray.append(drop)
        slots[slot] = .spray(drop)
    }

    private mutating func advance(_ incoming: Flash, in slot: Int, step: CombatStep) {
        guard incoming.elapsed <= incoming.duration else {
            release(slot)
            return
        }

        var value = incoming
        fired = fired || value.elapsed == 0
        value.elapsed += step.delta
        flashes.append(value)
        slots[slot] = .flash(value)
    }

    private mutating func advanceSmoke(
        _ incoming: Sprite, in slot: Int, step: CombatStep, random: inout CombatRandom
    ) {
        var sprite = incoming
        let duration = (step.delta * (3276 + random.rand16(.smokeUpdate) % 1638)) >> 12
        sprite.sample = sprite.elapsed
        sprite.expansion = sprite.travel
        sprite.elapsed += duration
        sprite.travel += duration
        // The last packet is drawn even when the update clears the slot.
        sprites.append(sprite)
        guard sprite.elapsed <= sprite.smokeDuration else {
            release(slot)
            return
        }

        if sprite.expansion > sprite.driftDelay {
            let amount = (duration * 409) >> 12
            sprite.position.x += (amount * CombatAngles.sine(sprite.pattern)) >> 12
            sprite.position.z += (amount * CombatAngles.sine(sprite.pattern + 1024)) >> 12
        }

        slots[slot] = .sprite(sprite)
    }

    private mutating func advanceBlood(_ incoming: Sprite, in slot: Int, step: CombatStep) {
        var sprite = incoming
        sprite.sample = sprite.elapsed
        sprite.elapsed += step.delta * sprite.pace
        guard sprite.elapsed < 5233 else {
            if sprite.anchor < 24 { anchors[sprite.anchor].flags &= ~1 }
            release(slot)
            return
        }

        sprite.position &+= movement(sprite.anchor)
        sprites.append(sprite)
        slots[slot] = .sprite(sprite)
    }

    private mutating func forgetEmptySplats() {
        for j in splats.indices where splats[j] >= 0 {
            if case .empty = slots[splats[j]] { splats[j] = -1 }
        }
    }
}
