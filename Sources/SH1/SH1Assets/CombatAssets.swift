import Foundation
import SHCore
import simd

/// EUR g_Vab_InfoTable, indexed by SFX id minus 1280.
package enum CombatCue: Int, Sendable, CaseIterable {
    case concrete = 1311, grass = 1312, floor4 = 1313, stumble = 1314, finish = 1316
    /// Harry falls on his back.
    case gasp = 1317
    case collapse = 1318, ground = 1319, breath = 1320, wound = 1326, bite = 1327, burn = 1328, beak = 1329
    case floor8 = 1330, floor9 = 1331, metal = 1332, stumbleMetal = 1333
    case stalkerNotice = 1363, stalkerAttack = 1364, stalkerHurt = 1365, stalkerGrab = 1366
    // The Stalker's IDs plus 65536. The school's VABs hold other samples there.
    case mumblerNotice = 66899, mumblerAttack = 66900, mumblerHurt = 66901, mumblerGrab = 66902
    case airCry = 1376, airPain = 1377, airCall = 1378, airAttack = 1379
    case airDeath = 1380, airHoverWing = 1381, airGlideWing = 1382, airTransition = 1383
    // The Air Screamer's IDs plus 65536. The Night Flutter's VABs hold other samples there.
    case nightCry = 66912, nightPain = 66913, nightCall = 66914, nightAttack = 66915
    case nightDeath = 66916, nightHoverWing = 66917, nightGlideWing = 66918, nightTransition = 66919
    /// Steps on floor 2, and on floor 9 in the houses of MAP0_S02.
    case floor2 = 1389, houseFloor9 = 1388
    /// The padlock of the bridge control room under a blow.
    case padlock = 1392
    case jackPain = 1400, jackHold = 1401, jackDrain = 1402, jackLeap = 1403, jackBreath = 1404, jackStep = 1405
    case growl = 1406, hurt = 1409, chase = 1410, leap = 1411, step = 1413, fall = 1414

    case splitCall = 1422, splitGrunt = 1474, splitHeadbutt = 1471, splitStep = 1472, splitKill = 1473
    case splitBite = 1475, droolDrop = 1476, splitRoar = 1477, splitDeath = 1479
    case bugBite = 1424, bugHurt = 1425, bugChirp = 1426, bugCall = 1427
    case larvalFright = 1429
    case nurseTriumph = 1506, nurseMoan = 1507, nurseGroan = 1508, nurseCut = 1509, nurseBruise = 1510
    case nurseShot = 1511, puppetDrag = 1512, puppetStep = 1519
    case doctorTriumph = 1513, doctorMoan = 1514, doctorGroan = 1515, doctorCut = 1516, doctorBruise = 1517
    case doctorShot = 1518
    case wormHum = 1525, wormGurgle = 1527
    /// A step on the floor of the hall under the mall.
    case hallStep = 1557
    case feelerCry = 1558, feelerBurrow = 1559, feelerAcid = 1561, feelerRise = 1566, feelerCrawl = 1567
    case mothCry = 1569, mothHurt = 1570, mothSting = 1571, mothSpit = 1572, mothDeath = 1573
    /// It breaks the surface of the water.
    case clawSurface = 1577
    case clawStep = 1578, clawGround = 1579, clawHurt = 1580, clawLanding = 1581
    case clawSplash = 1582, clawCall = 1583, clawOverhead = 1584
    case carousel = 1617, cybilRide = 1618, pistolCock = 1620, pistolDrop = 1621, cybilShot = 1622, cybilStrike = 1630
    /// The parasite leaves Cybil: her pain, and the end of it.
    case cybilRelief = 1631, cybilPain = 1632
    /// The Incubator throws Harry back.
    case repulse = 1673
    /// The Incubus dies, and beats its wings.
    case incubusDeath = 1676, wingBeat = 1678
    /// Its lightning. The last one sounds while lightning gathers, the one before it when a bolt hits him.
    case thunderClap = 1680, thunderRoll = 1681, boltStrike = 1682, boltHit = 1683
    /// The world around the last scene trembles, and once more after Kaufmann has come.
    case tremor = 1689, lastTremor = 1688
    // The same IDs plus 65536. Each of these sounds has two tones, and `SdVoKeyOn` plays both.
    case tremorEcho = 67225, lastTremorEcho = 67224
    /// Fire that has fallen burns on the ground, and embers burst.
    case groundFire = 1692, emberBurst = 1694

    /// Harry's steps on the floors of MAP0_S00. All of them come from the standard bank.
    static let footsteps: [CombatCue] = [.concrete, .grass, .floor4, .metal, .floor8, .floor9]

    /// The VAB that the cue's own map loads. The outdoor maps share programs
    /// 2 and 3, but only MAP2_S02 has JACK's tones (g_AmbienceTaskLoad).
    enum Bank: String, CaseIterable {
        case standard = "1ST/BASE.VAB"
        case outdoor = "SND/MAP200.VAB"
        case central = "SND/MAP201.VAB"
        case sewer = "SND/MAP500.VAB"
        case school = "SND/MAP100.VAB"
        case night = "SND/MAP402.VAB"
        case nowhere = "SND/MAP702.VAB"
        case hospital = "SND/MAP303.VAB"
        case boiler = "SND/MAP105.VAB"
        case mall = "SND/MAP403.VAB"
        case roof = "SND/MAP405.VAB"
        case carousel = "SND/MAP604.VAB"
        case nursery = "SND/MAP703.VAB"
    }

    /// The SFX ID. Cues from different VABs can share one.
    package var id: Int { rawValue & 0xffff }

    /// What a Night Flutter plays in place of an Air Screamer's cry. Other cues stay as they are.
    var nocturnal: CombatCue { CombatCue(rawValue: rawValue + 0x10000) ?? self }

    var bank: Bank {
        switch rawValue {
        case 1429, 66899...66902: .school
        case 66912...66919: .night
        case 1363...1366: .nowhere
        case ..<1376: .standard
        case 1400...1405: .central
        case 1422, 1471...1479: .boiler
        case 1506...1519, 1525, 1527: .hospital
        case 1424...1427, 1577...1584: .sewer
        case 1557...1567: .mall
        case 1569...1573: .roof
        case 1617...1632: .carousel
        case 1673...1694, 67224...67225: .nursery
        default: .outdoor
        }
    }

    var program: Int {
        switch self {
        case .concrete, .grass, .floor4, .stumble, .finish, .gasp, .floor9, .stumbleMetal: 0
        case .collapse, .ground, .breath, .wound, .bite, .burn, .beak, .floor8, .metal, .padlock: 1
        case .mothCry, .mothHurt, .mothSting, .mothSpit, .mothDeath, .cybilStrike, .cybilRelief, .cybilPain: 1
        case .airCry, .airPain, .airCall, .airAttack, .airDeath, .airHoverWing, .airGlideWing, .airTransition: 2
        case .nightCry, .nightPain, .nightCall, .nightAttack: 2
        case .nightDeath, .nightHoverWing, .nightGlideWing, .nightTransition: 2
        case .jackPain, .jackHold, .jackDrain, .jackLeap, .jackBreath, .jackStep: 2
        case .growl, .hurt, .chase, .leap, .step, .fall: 3
        case .stalkerNotice, .stalkerAttack, .stalkerHurt, .stalkerGrab: 3
        case .mumblerNotice, .mumblerAttack, .mumblerHurt, .mumblerGrab: 3
        case .nurseTriumph, .nurseMoan, .nurseGroan, .nurseCut, .nurseBruise, .nurseShot, .puppetDrag, .puppetStep: 3
        case .doctorTriumph, .doctorMoan, .doctorGroan, .doctorCut, .doctorBruise, .doctorShot: 3
        case .clawStep, .clawGround, .clawHurt, .clawCall, .clawOverhead: 2
        case .clawSurface, .clawLanding, .clawSplash, .wormHum, .wormGurgle: 0
        case .splitCall, .splitGrunt, .splitHeadbutt, .splitStep, .splitKill, .splitBite, .droolDrop: 0
        case .splitRoar, .splitDeath: 0
        case .carousel, .cybilRide, .pistolCock, .pistolDrop, .cybilShot: 0
        case .floor2, .houseFloor9, .hallStep, .feelerCry, .feelerBurrow, .feelerAcid, .feelerRise, .feelerCrawl: 0
        case .repulse, .incubusDeath, .wingBeat, .thunderClap, .thunderRoll, .boltStrike, .boltHit: 0
        case .bugBite, .bugHurt, .bugChirp, .bugCall, .larvalFright: 4
        case .tremor, .tremorEcho, .lastTremor, .lastTremorEcho: 1
        case .groundFire, .emberBurst: 2
        }
    }

    var note: Int {
        switch self {
        case .concrete: 5
        case .grass: 15
        case .floor4: 25
        case .stumble: 58
        case .floor8: 15
        case .floor9, .houseFloor9: 95
        case .floor2: 105
        case .metal: 5
        case .stumbleMetal: 60
        case .finish: 62
        case .gasp: 63
        case .collapse: 48
        case .ground: 49
        case .breath: 50
        case .wound: 57
        case .bite: 58
        case .burn: 59
        case .beak: 60
        case .stalkerNotice, .stalkerAttack, .stalkerHurt, .stalkerGrab,
            .mumblerNotice, .mumblerAttack, .mumblerHurt, .mumblerGrab:
            id - 1314
        case .airCry, .nightCry, .padlock: 48
        case .airPain, .nightPain: 49
        case .airCall, .nightCall: 50
        case .airAttack, .nightAttack: 51
        case .airDeath, .nightDeath: 55
        case .airHoverWing, .nightHoverWing: 52
        case .airGlideWing, .nightGlideWing: 54
        case .airTransition, .nightTransition: 53
        case .jackPain, .jackHold, .jackDrain, .jackLeap, .jackBreath: rawValue - 1343
        case .jackStep: 15
        case .growl: 48
        case .hurt: 51
        case .chase: 52
        case .leap: 54
        case .step: 25
        case .fall: 56
        case .splitHeadbutt: 36
        case .splitStep: 5
        case .splitKill: 37
        case .splitCall: 38
        case .splitGrunt: 39
        case .splitBite: 40
        case .droolDrop: 41
        case .splitRoar: 42
        case .splitDeath: 44
        case .bugBite, .bugHurt, .bugChirp, .bugCall: rawValue - 1424 + 48
        case .larvalFright: 55
        case .puppetDrag: 35
        case .nurseTriumph, .nurseMoan, .nurseGroan, .nurseCut, .nurseBruise, .nurseShot,
            .doctorTriumph, .doctorMoan, .doctorGroan, .doctorCut, .doctorBruise, .doctorShot, .puppetStep:
            id < 1512 ? id - 1458 : id - 1459
        case .hallStep: 25
        case .feelerRise: 48
        case .feelerCry: 56
        case .feelerBurrow: 57
        case .feelerAcid: 59
        case .feelerCrawl: 62
        case .mothCry, .mothHurt, .mothSting, .mothSpit, .mothDeath: rawValue - 1520
        case .wormHum: 52
        case .wormGurgle: 53
        case .carousel, .cybilRide, .pistolCock, .pistolDrop: rawValue - 1565
        case .cybilShot, .cybilStrike, .groundFire: 48
        case .cybilRelief: 49
        case .cybilPain, .emberBurst: 50
        case .tremor, .tremorEcho, .lastTremor, .lastTremorEcho: 52
        case .repulse, .incubusDeath, .wingBeat, .thunderClap, .thunderRoll, .boltStrike, .boltHit: rawValue - 1620
        case .clawStep: 35
        case .clawGround: 48
        case .clawSurface: 49
        case .clawHurt: 49
        case .clawLanding: 51
        case .clawSplash: 52
        case .clawCall: 50
        case .clawOverhead: 51
        }
    }

    /// Which of the tones with its note it is, if there are two.
    /// The cue for the other tone of a sound that has two.
    package var echo: Self? {
        switch self {
        case .tremor: .tremorEcho
        case .lastTremor: .lastTremorEcho
        default: nil
        }
    }

    private var tone: (index: Int, count: Int) {
        switch self {
        case .tremor, .lastTremor: (0, 2)
        case .tremorEcho, .lastTremorEcho: (1, 2)
        default: (0, 1)
        }
    }

    func sound(in bank: SoundBank) throws -> SoundEffect {
        try bank.effect(program: program, note: note, tone: tone)
    }
}

package enum Weapon: Int, CaseIterable, Sendable {
    case handgun, shotgun, pipe, rifle, knife, hammer, axe, katana, blaster, chainsaw, drill

    // g_Player_EquippedWeaponInfos, Combat_HitSfxPlay and the FUEL
    // program in the PAL g_Vab_InfoTable. Notes start at 48.
    package var fuelTones: (swing: Int, impact: Int)? {
        switch self {
        case .knife: (0, 4)
        case .pipe, .hammer: (1, 3)
        case .axe: (2, 3)
        case .katana: (5, 4)
        case .handgun, .shotgun, .rifle, .blaster, .chainsaw, .drill: nil
        }
    }

    package var isGasPowered: Bool { self == .chainsaw || self == .drill }
    package var isMelee: Bool { isGasPowered || fuelTones != nil }
    /// Player_CombatStateUpdate 4532–4541. Harry stops walking to swing one of these.
    package var stopsToStrike: Bool { self == .pipe || self == .hammer || self == .drill || self == .katana }
    package var hasMagazine: Bool { !isMelee && self != .blaster }
}

struct WeaponLayer {
    let bank: Data
    let sample: PoseSample
    let weight, pitch, yaw: Float
}

/// The same skeleton drives HERO and the PLM attached to HarryBone_RightHand.
package struct Armament: Sendable {
    package let model: CharacterModel
    let bank: Data
    package let attack: SoundEffect
    /// Gas tools have no `reload` and `empty`, and only the drill has a `starter`.
    package let reload, empty, impact, starter: SoundEffect?
    let weapon: Weapon

    private func layer(_ upper: PoseSample?, weight: Float, pitch: Float, yaw: Float) -> WeaponLayer? {
        let keys = 0..<(HeroAnimation.firstWeaponKey + bank.count / HeroAnimation.keySize)
        guard let upper, keys.contains(upper.frame), keys.contains(upper.next) else { return nil }
        return WeaponLayer(bank: bank, sample: upper, weight: weight, pitch: pitch, yaw: yaw)
    }

    var tip: SIMD3<Int> { handOffset(reach: nil) }

    // Player_CombatUpdate 7891–7934, Q12 range to Q8 right-hand
    // coordinates. The knife uses a longer reach on a held attack.
    private func handOffset(reach: Int?) -> SIMD3<Int> {
        switch weapon {
        case .handgun: [2, -15, 71]
        case .shotgun: [3, -18, 109]
        case .rifle: [-2, -35, 221]
        case .blaster: [0, -39, 87]
        case .pipe: [15, -112, 180]
        case .knife: Self.knifeOffset(reach ?? 1638)
        case .hammer: [8, -125, 188]
        case .axe: [0, -140, 77]
        case .katana: [8, -188, 17]
        case .chainsaw: [7, -67, 247]
        case .drill: [0, -45, 180]
        }
    }

    private static func knifeOffset(_ range: Int) -> SIMD3<Int> {
        [(range * 15) >> 12, -((range * 75) >> 11), (range * 75) >> 13]
    }

    package func anchors(
        hero: CharacterModel, locomotion: PoseSample, upper: PoseSample?,
        position: SIMD3<Float>, heading: Float, pitch: Float, yaw: Float,
        reach: Int? = nil
    ) -> (hand: SIMD3<Float>, tip: SIMD3<Float>) {
        let bone = hero.motion.combatBone(
            10, bank: bank, lower: locomotion, upper: upper, position: position,
            heading: CombatBone.angle(heading), pitch: CombatBone.angle(pitch),
            yaw: CombatBone.angle(yaw))
        return (bone.world(), bone.world(handOffset(reach: reach)))
    }

    /// Harry's pose with the weapon, which hangs on the same joints. `nil` for another rig.
    ///
    /// - Parameters:
    ///   - mapBank: Has every key after those of HERO, in place of the weapon's.
    ///   - story: The keys of a scene that he blends from. The weapon has other keys with the same numbers.
    ///   - style: Another way to draw the clips. The keys of a `mapBank` stay as they are.
    package func pose(
        hero: CharacterModel, locomotion: PoseSample, from: PoseSample?, blend: Float,
        upper: PoseSample?, weight: Float, pitch: Float, yaw: Float = 0, running: Bool = false,
        mapBank: Data? = nil, story: HeroKeys? = nil, style: (any PoseStyle)? = nil
    ) -> CharacterPose? {
        skeleton(
            hero: hero, locomotion: locomotion, from: from, blend: blend, upper: upper, weight: weight,
            pitch: pitch, yaw: yaw, mapBank: mapBank, story: story, style: style
        ).map {
            CharacterPose($0, variants: hero.visibleHands(weapon: weapon, running: running))
        }
    }

    func skeleton(
        hero: CharacterModel, locomotion: PoseSample, from: PoseSample?, blend: Float,
        upper: PoseSample?, weight: Float, pitch: Float, yaw: Float, mapBank: Data?, story: HeroKeys? = nil,
        style: (any PoseStyle)? = nil
    ) -> [Transform]? {
        guard hero.name == "HERO", hero.jointCount == 18, hero.frameCount == HeroAnimation.firstWeaponKey else {
            return nil
        }
        let crossesBanks = max(locomotion.frame, locomotion.next) >= HeroAnimation.firstWeaponKey && mapBank == nil
        let layer = layer(upper ?? (crossesBanks ? locomotion : nil), weight: weight, pitch: pitch, yaw: yaw)
        return hero.skeleton(
            sample: locomotion, from: from, blend: blend, style: mapBank == nil ? style : nil, story: story,
            upper: layer, mapBank: mapBank)
    }
}

/// Harry's reactions and the hold live in different map banks that reuse
/// the same key numbers.
package enum HarryReaction: Sendable {
    case torso, feet, pinned, legs, embraced
    /// By the neck in the hands of Cybil, and thrown down by her shots.
    case strangled
}

/// Immutable disc resources shared by World snapshots, the rig and the renderer.
package final class CombatAssets: Sendable {
    package let dog, wormhead: CharacterModel
    package let airScreamer, nightFlutter: CharacterModel
    package let scratcher: ScratcherAssets
    package let creeper: CreeperAssets
    package let romper: RomperAssets
    package let stalker, mumbler: StalkerAssets
    package let larvalStalker: LarvalStalkerAssets
    package let bloodsucker: BloodsuckerAssets
    package let splitHead: SplitHeadAssets
    package let twinfeeler: TwinfeelerAssets
    package let floatstinger: FloatstingerAssets
    package let monsterCybil: MonsterCybilAssets
    package let monsterIncubator: MonsterIncubatorAssets
    package let incubus: IncubusAssets
    /// What both bosses of the last room share.
    package let lightningSheets: LightningSheets
    package let halo: HaloAssets
    package let fires: FallingFireAssets
    package let embers: EmberAssets
    package let angle: AngleTable
    /// The Grey Child of the prologue, as European discs show it.
    package let child: StalkerAssets
    /// The Mumblers of the story, as every map with them holds them.
    private let mumblers: [StalkerMap: StalkerAssets]
    package let nurse, doctor: PuppetAssets
    package let hero: CharacterModel
    package let cues: [CombatCue: SoundEffect]
    /// Only combat damage uses this bank. The opening's independent
    /// story playback keeps the entire original HB_M0S00 track.
    package let mapBank: Data
    private let footBank: Data

    // MAP2_S00 uses 801...815 for a head injury, MAP5_S00 for
    // DamageFeetBack, MAP2_S02, MAP7_S02, MAP3_S03 and MAP6_S04 for the holds. Keep the banks intact
    // through death blends.
    /// - Parameter story: Harry's keys on a map of the story, which has his usual reactions as well.
    package func bank(_ reaction: HarryReaction, story: HeroKeys? = nil) -> Data {
        switch reaction {
        case .torso: story?.hasUsualReactions == true ? story?.bank ?? mapBank : mapBank
        case .feet: footBank
        case .pinned: romper.harryBank
        case .legs: stalker.harryBank
        case .embraced: nurse.harryBank
        case .strangled: monsterCybil.harryBank
        }
    }
    package let airFrames: AirFrames
    package let dogCollision: GroanerCollision
    package let effects: Atlas
    package let drool: DroolSprites
    package let beamAtlas: BeamAtlas
    package let lensFlare: LensFlareAtlas
    private let weapons: [Armament]
    package subscript(_ weapon: Weapon) -> Armament { weapons[weapon.rawValue] }

    /// The Mumbler of a map. A map without one of its own gets that of the school.
    package func mumbler(in map: MapName) -> StalkerAssets {
        StalkerMap(rawValue: map.id).flatMap { mumblers[$0] } ?? mumbler
    }

    package func footStrike(_ sample: PoseSample, position: SIMD3<Float>, heading: Float, weapon: Weapon? = nil) -> (
        foot: SIMD3<Float>, toe: SIMD3<Float>
    ) {
        let foot = hero.motion.combatBone(
            17, bank: weapon.map { self[$0].bank } ?? Data(), lower: sample, upper: nil, position: position,
            heading: CombatBone.angle(heading), pitch: 0, yaw: 0)
        return (foot.world(), foot.world([0, 60, 134]))
    }

    package struct MotorAnchors: Sendable {
        package let right, left, exhaust: SIMD3<Float>
    }

    // Player_CombatUpdate 7996–8028 and func_8006342C 2155–2175.
    // The starter cord joins the two hands. The exhaust has its own
    // local offset on the right hand, distinct from the attack tip.
    package func motorAnchors(
        _ weapon: Weapon, lower: PoseSample, upper: PoseSample?, action: PoseSample?,
        position: SIMD3<Float>, heading: Float, pitch: Float, yaw: Float,
        reaction: HarryReaction = .torso
    ) -> MotorAnchors {
        let bank = action != nil ? self.bank(reaction) : self[weapon].bank
        func hand(_ bone: Int) -> CombatBone {
            hero.motion.combatBone(
                bone, bank: bank, lower: action ?? lower, upper: action ?? upper,
                position: position, heading: CombatBone.angle(heading),
                pitch: CombatBone.angle(pitch), yaw: CombatBone.angle(yaw),
                firstFrame: action == nil ? nil : HeroKeys.first)
        }
        let right = hand(10)
        return MotorAnchors(
            right: right.world(), left: hand(6).world(),
            exhaust: right.world(weapon == .chainsaw ? [2, 20, 57] : [2, 24, 67]))
    }

    /// One of Harry's joints while a scene of a map poses him.
    ///
    /// - Parameter keys: Those of the map.
    package func bone(
        _ index: Int, sample: PoseSample, keys: HeroKeys, at position: SIMD3<Float>, facing heading: Float
    ) -> CombatBone? {
        guard keys.contains(sample.frame) else { return nil }

        return hero.motion.combatBone(
            index, bank: keys.bank, lower: sample, upper: nil, position: position,
            heading: CombatBone.angle(heading), pitch: 0, yaw: 0, firstFrame: HeroKeys.first)
    }

    /// A full-body action of an unarmed Harry, such as his fall.
    package func deathPose(
        _ sample: PoseSample, from: PoseSample? = nil, blend: Float = 1,
        reaction: HarryReaction = .torso, story: HeroKeys? = nil, raisesLighter: Bool = false
    ) -> CharacterPose {
        CharacterPose(
            deathSkeleton(
                sample, from: from, blend: blend, reaction: reaction, story: story, raisesLighter: raisesLighter),
            variants: hero.visibleHands(raisesLighter: raisesLighter))
    }

    func deathSkeleton(
        _ sample: PoseSample, from: PoseSample?, blend: Float, reaction: HarryReaction, story: HeroKeys? = nil,
        raisesLighter: Bool = false
    ) -> [Transform] {
        hero.skeleton(
            sample: sample, from: from, blend: blend, mapBank: bank(reaction, story: story),
            raisesLighter: raisesLighter)
    }

    /// Where Harry sees from: 38/256 m above the joint of his head.
    package func eyes(_ sample: PoseSample, position: SIMD3<Float>, heading: Float) -> SIMD3<Float> {
        hero.motion.combatBone(
            2, bank: Data(), lower: sample, upper: nil, position: position,
            heading: CombatBone.angle(heading), pitch: 0, yaw: 0
        ).world([0, -38, 0])
    }

    package init(_ library: Library) throws {
        cues = try Self.loadCues(library)
        dog = try library.model("DOG")
        wormhead = try library.model("DG2")
        airScreamer = try library.model("BIRD")
        nightFlutter = try library.model("BD2")
        scratcher = try ScratcherAssets(library)
        creeper = try CreeperAssets(library)
        romper = try RomperAssets(library)
        stalker = try StalkerAssets(library)
        let mumbler = try StalkerAssets(library, map: .map1S00)
        self.mumbler = mumbler
        mumblers = try StalkerMap.allCases.filter { $0.species == .mumbler }.reduce(into: [:]) { copies, map in
            copies[map] = try StalkerAssets(library, mumbler, in: map)
        }
        larvalStalker = try LarvalStalkerAssets(library)
        bloodsucker = try BloodsuckerAssets(library)
        splitHead = try SplitHeadAssets(library)
        twinfeeler = try TwinfeelerAssets(library)
        floatstinger = try FloatstingerAssets(library)
        monsterCybil = try MonsterCybilAssets(library)
        angle = try AngleTable(library)
        monsterIncubator = try MonsterIncubatorAssets(library, angle: angle)
        incubus = try IncubusAssets(library, angle: angle)
        lightningSheets = try LightningSheets(library)
        let lastMap = try library.file("VIN/MAP7_S03.BIN")
        halo = try HaloAssets(lastMap)
        fires = try FallingFireAssets(lastMap)
        embers = try EmberAssets(lastMap)
        child = try StalkerAssets(library, map: .map0S00)
        nurse = try PuppetAssets(library, species: .nurse)
        doctor = try PuppetAssets(library, species: .doctor)
        let birds = [airScreamer, nightFlutter]
        guard
            birds.allSatisfy({
                $0.jointCount == 17 && $0.frameCount == 524 && $0.motion.stride == 147 && $0.motion.scale == 2
                    && $0.motion.translations == 1
            })
        else {
            throw FormatError("Unexpected BIRD skeleton or animation bank.")
        }
        guard wormhead.jointCount == dog.jointCount, wormhead.frameCount == dog.frameCount else {
            throw FormatError("Unexpected DG2 skeleton or animation bank.")
        }
        hero = try CharacterModel(
            name: "HERO", geometry: library.file("CHARA/HERO.ILM"),
            texture: library.file("CHARA/HERO.TIM"), motion: library.file("ANIM/HB_BASE.ANM"),
            texturePath: "CHARA/HERO.TIM", motionPath: "ANIM/HB_BASE.ANM")
        // PAL MAP0_S00 header has one more word than the named fields in
        // map.h. Verify both the status remap and the actual playback keys.
        let overlay = try library.file("VIN/MAP0_S00.BIN")
        var reactions = try library.file("ANIM/HB_M0S00.ANM")
        try Self.validateOpeningReactions(overlay, reactions: reactions)
        let enemy = try library.file("VIN/MAP2_S00.BIN")
        // The crash map lacks DamageHead (logical status 242).
        // Use the enemy map's native keys in otherwise unused space in
        // the practice reaction bank. A death link can cross both clips.
        let town = try library.file("ANIM/HB_M2S00.ANM")
        try Self.validateHeadReaction(enemy)
        let bytes = HeroAnimation.mapBytes(HeroAnimation.headReaction)
        try reactions.check(bytes.lowerBound, bytes.count)
        try town.check(bytes.lowerBound, bytes.count)
        reactions.replaceSubrange(bytes, with: town[bytes])
        mapBank = reactions
        let feet = HeroAnimation.mapBytes(HeroAnimation.footReactions)
        try reactions.check(feet.lowerBound, feet.count)
        reactions.replaceSubrange(feet, with: creeper.footClips)
        footBank = reactions
        try AirScreamerMotion.validate(enemy)
        airFrames = try AirFrames(enemy)
        dogCollision = try GroanerCollision(enemy)
        // EUR Groaner walking row and sharedData_800EEE3C_2_s00 entry 2.
        try enemy.check(0x25830, 8)
        guard enemy.u32(0x25730) == 11 * 4096 + 2048,
            enemy.u16(0x25734) == 371, enemy.u16(0x25736) == 396,
            enemy.u32(0x25830) == 3 * 4096, enemy.u32(0x25834) == 4 * 4096
        else {
            throw FormatError("Unknown MAP2_S00 Groaner walk or sight table.")
        }
        let sprites = try library.file("TIM/BG_ETC.TIM")
        beamAtlas = try BeamAtlas(sprites)
        lensFlare = try LensFlareAtlas(Atlas(sprites))
        effects = try Atlas(library.file("TIM/BLD.TIM"))
        guard effects.width == 256, effects.height == 256, effects.palettes == 16 else {
            throw FormatError("Unexpected BLD effects atlas.")
        }
        drool = try DroolSprites(effects: effects, strands: library.file("TIM/EF.TIM"))
        let base = try library.file("ANIM/HB_BASE.ANM")
        let motion = try Motion(base)
        guard motion.frames == HeroAnimation.firstWeaponKey, motion.stride == HeroAnimation.keySize,
            motion.joints.count == 18,
            motion.joints.dropFirst().allSatisfy({ $0.rotation >= 0 }), dog.frameCount >= 397
        else {
            throw FormatError("Unexpected PAL combat rig.")
        }
        weapons = try Self.loadWeapons(library, base: base, motion: motion)
    }

    private static func loadCues(_ library: Library) throws -> [CombatCue: SoundEffect] {
        let banks = try Dictionary(
            uniqueKeysWithValues: CombatCue.Bank.allCases.map { ($0, try SoundBank(library.file($0.rawValue))) })
        return try Dictionary(
            uniqueKeysWithValues: CombatCue.allCases.map { cue in
                guard let bank = banks[cue.bank] else { throw FormatError("Missing sound bank for \(cue).") }
                return (cue, try cue.sound(in: bank))
            })
    }

    private static func validateOpeningReactions(_ overlay: Data, reactions: Data) throws {
        try overlay.check(0, 0x40)
        let clips = Int(overlay.u32(0x38)) - MapEvent.overlayBase
        let remap = Int(overlay.u32(0x3c)) - MapEvent.overlayBase
        try overlay.check(clips, 12 * 16)
        try overlay.check(remap, 40 * 8)
        try reactions.check(0, (790 - HeroKeys.first) * HeroAnimation.keySize)
        guard overlay.u16(remap + 10) == 202, overlay.u8(remap + 8) == 78,
            overlay.u16(remap + 14) == 713,
            overlay.u16(clips + 60) == 678, overlay.u16(clips + 62) == 713,
            overlay.u32(clips + 56) == 10 * 4096
        else {
            throw FormatError("Unknown MAP0_S00 death animation.")
        }
        // The link into each active row has its own speed and target.
        for (i, start) in [678, 718, 737, 758, 777].enumerated() {
            let link = clips + (2 + 2 * i) * 16
            guard overlay.u32(link) == 0x800446e8, overlay.u32(link + 16) == 0x80044434,
                overlay.u32(link + 8) == 10 * 4096, overlay.u16(link + 14) == start
            else {
                throw FormatError("Unknown MAP0_S00 damage transition.")
            }
        }
        for (i, start) in [718, 737, 758, 777].enumerated() {
            let record = clips + (5 + 2 * i) * 16
            guard
                (0..<40).contains(where: {
                    overlay.u16(remap + $0 * 8 + 2) == 210 + i && overlay.u8(remap + $0 * 8) == 80 + 2 * i
                        && overlay.u16(remap + $0 * 8 + 6) == 732 + i * 19
                }),
                overlay.u16(record + 12) == start, overlay.u16(record + 14) == 732 + i * 19,
                overlay.u32(record + 8) == 15 * 4096
            else {
                throw FormatError("Unknown MAP0_S00 torso damage animation.")
            }
        }
    }

    private static func validateHeadReaction(_ enemy: Data) throws {
        try enemy.check(0, 0x40)
        let table = enemy.u32(0x3c) - MapEvent.overlayBase + 7 * 8
        let head = enemy.u32(0x38) - MapEvent.overlayBase + (90 - 76) * 16
        try enemy.check(table, 8)
        try enemy.check(head, 32)
        guard enemy.u8(table) == 90, enemy.u16(table + 2) == 242,
            enemy.u16(table + 4) == 801, enemy.u16(table + 6) == 815,
            enemy.u32(head + 8) == 10 * 4096, enemy.u16(head + 14) == 801,
            enemy.u32(head + 24) == 15 * 4096,
            enemy.u16(head + 28) == 801, enemy.u16(head + 30) == 815
        else {
            throw FormatError("Unknown MAP2_S00 head damage animation.")
        }
    }

    /// The note of tone 0 in every weapon's VAB.
    private static let firstNote = 48

    private static func loadWeapons(_ library: Library, base: Data, motion: Motion) throws -> [Armament] {
        try Weapon.allCases.map { weapon in
            let name, suffix, sound: String
            let last: Int
            switch weapon {
            case .handgun: (name, suffix, sound, last) = ("HANDGUN", "4", "PISTOL", 658)
            case .shotgun: (name, suffix, sound, last) = ("SHOTGUN", "52", "SHOTGUN", 641)
            case .rifle: (name, suffix, sound, last) = ("RIFLE", "51", "RIFEL", 642)
            case .pipe: (name, suffix, sound, last) = ("PIPE", "2", "FUEL", 659)
            case .knife: (name, suffix, sound, last) = ("KNIFE", "3", "FUEL", 629)
            case .hammer: (name, suffix, sound, last) = ("HAMMER", "2", "FUEL", 659)
            case .axe: (name, suffix, sound, last) = ("AXE", "1", "FUEL", 635)
            case .katana: (name, suffix, sound, last) = ("KATANA", "9", "FUEL", 625)
            case .chainsaw: (name, suffix, sound, last) = ("CSAW", "6", "SAW", 655)
            case .drill: (name, suffix, sound, last) = ("DRILL", "8", "DRILL", 640)
            case .blaster: (name, suffix, sound, last) = ("HPRGUN", "53", "HYPER", 579)
            }
            let texture =
                switch weapon {
                case .pipe, .katana, .blaster, .chainsaw, .drill: "ITEM/\(name).TIM"
                default: "CHARA/HERO.TIM"
                }
            let path = "ANIM/HB_WEP\(suffix).ANM"
            let keys = try library.file(path)
            try keys.check(0, (last - HeroAnimation.firstWeaponKey + 1) * motion.stride)
            let item = try CharacterModel(
                name: name, geometry: library.file("ITEM/\(name).PLM"),
                texture: library.file(texture), motion: base,
                texturePath: texture, motionPath: path, attachment: 10)
            let vab = try SoundBank(library.file("SND/\(sound).VAB"))
            func effect(_ tone: Int) throws -> SoundEffect { try vab.effect(program: 0, note: firstNote + tone) }
            // g_Vab_InfoTable 20...23. Both gasoline banks use
            // tone 0 for contact. The drill has a separate startup voice.
            let attackTone =
                switch weapon {
                case .drill: 2
                case .chainsaw: 1
                default: weapon.fuelTones?.swing ?? 0
                }
            let impactTone = weapon.isGasPowered ? 0 : (weapon.fuelTones?.impact ?? 3)
            return try Armament(
                model: item, bank: keys, attack: effect(attackTone),
                reload: weapon.hasMagazine ? effect(1) : nil, empty: weapon.hasMagazine ? effect(2) : nil,
                impact: weapon == .blaster ? nil : effect(impactTone),
                starter: weapon == .drill ? effect(1) : nil,
                weapon: weapon)
        }
    }
}

/// A test that fails shows each value of its expectation with all of its parts. The models and samples are far too
/// many. See `World`.
extension CombatAssets: CustomReflectable {
    package var customMirror: Mirror { Mirror(self, children: []) }
}
