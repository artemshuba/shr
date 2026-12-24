import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// What the program on the disc answered to the same situations, from a MIPS interpreter that runs `bgmEvent` of
/// each map. It has no part of SHR in it. The digests cover the song that the map picks, its layers, fade and
/// limits, and the event flags that it leaves behind.
private struct RuleReference: CustomTestStringConvertible {
    /// The maps of one kind answer alike.
    let maps: [MapName]
    let rooms: Int
    let songs: [Int]
    let picksSong: Bool
    let digest: UInt64

    var testDescription: String { maps.map(\.file).joined(separator: ", ") }

    /// - Parameter maps: Chapters with their sections.
    init(_ maps: [Int: [Int]], rooms: Int, songs: [Int], picksSong: Bool = false, digest: UInt64) {
        self.maps = maps.flatMap { chapter, sections in sections.map { MapName(chapter, $0) } }
        self.rooms = rooms
        self.songs = songs
        self.picksSong = picksSong
        self.digest = digest
    }
}

private let ruleReferences = [
    RuleReference(
        [0: [0]], rooms: 1, songs: [3],
        digest: 0xee7f_4658_d216_b56b),
    RuleReference(
        [0: [1]], rooms: 1, songs: [9, 30, 6], picksSong: true,
        digest: 0xea72_8a11_925c_402c),
    RuleReference(
        [0: [2], 5: [2, 3]], rooms: 21, songs: [6, 7, 29, 34, 20, 23], picksSong: true,
        digest: 0x2004_c534_6017_56dc),
    RuleReference(
        [1: [0, 1]], rooms: 42, songs: [18, 4],
        digest: 0xf8a5_8012_82a3_294e),
    RuleReference(
        [1: [2, 3, 4]], rooms: 42, songs: [11, 4],
        digest: 0x9b2f_bd31_e2e8_0275),
    RuleReference(
        [1: [5]], rooms: 42, songs: [26, 4],
        digest: 0x40a1_5924_c4e0_4dfe),
    RuleReference(
        [1: [6]], rooms: 42, songs: [8, 4],
        digest: 0x67fc_b40e_f514_93b2),
    RuleReference(
        [2: [0, 3]], rooms: 41, songs: [6, 4],
        digest: 0xf96e_cdf6_eca0_1fb0),
    RuleReference(
        [2: [1, 4], 4: [1]], rooms: 21, songs: [27, 6, 7, 29, 34], picksSong: true,
        digest: 0x51e1_8c0d_a5fb_b1b8),
    RuleReference(
        [2: [2], 4: [0, 6]], rooms: 41, songs: [6, 4],
        digest: 0x6659_c963_0b45_d17e),
    RuleReference(
        [3: [0, 1, 6]], rooms: 42, songs: [16, 25, 34, 4], picksSong: true,
        digest: 0x0518_fe0e_ba70_d1f4),
    RuleReference(
        [3: [2, 3, 4, 5], 4: [4]], rooms: 60, songs: [8, 2, 31, 32], picksSong: true,
        digest: 0xefac_112f_1436_eb03),
    RuleReference(
        [4: [2, 3, 5]], rooms: 22, songs: [17, 13, 33],
        digest: 0x6de3_d6cb_1b55_c565),
    RuleReference(
        [5: [0]], rooms: 22, songs: [28, 4],
        digest: 0x6342_2dbf_18e2_6554),
    RuleReference(
        [5: [1]], rooms: 14, songs: [7, 4],
        digest: 0x6741_ed7c_8964_eaba),
    RuleReference(
        [6: [0, 2]], rooms: 22, songs: [20, 21, 5, 41],
        digest: 0x88a7_5ff8_7834_4bbe),
    RuleReference(
        [6: [1]], rooms: 21, songs: [23, 20], picksSong: true,
        digest: 0x405b_8cb9_13bd_d467),
    RuleReference(
        [6: [3]], rooms: 22, songs: [12, 4],
        digest: 0x7e0f_c053_bf5b_dc99),
    RuleReference(
        [6: [4, 5]], rooms: 6, songs: [36, 39, 37], picksSong: true,
        digest: 0x5776_2b85_7181_68d0),
    RuleReference(
        [7: [0, 1, 2]], rooms: 38, songs: [5, 4, 10, 15, 14, 22, 29], picksSong: true,
        digest: 0x608a_1fe4_4983_4073),
    RuleReference(
        [7: [3]], rooms: 38, songs: [5, 4, 10, 15, 14, 22, 29, 35, 40], picksSong: true,
        digest: 0xb515_f2cc_631f_2e26),
]

/// The generator that the reference run shares.
private struct ReferenceRandom {
    private var seed: UInt32 = 1

    mutating func next() -> Int {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Int(seed >> 8)
    }
}

/// The situations of the reference run.
private struct RuleSituations {
    private static let flags =
        [
            20, 23, 39, 47, 48, 49, 71, 72, 96, 98, 100, 107, 121, 122, 133, 146, 165, 182, 190, 195, 197, 211, 237,
            260, 285, 286, 293, 294, 295, 296, 298, 299, 303, 311, 312, 314, 320, 324, 327, 329, 330, 333, 334, 338,
            339, 340, 348, 350, 352, 354, 378, 379, 381, 391, 395, 402, 410, 417, 418, 419, 423, 424, 425, 426, 427,
            431, 435, 437, 440, 443, 444, 445, 446, 447, 448, 455, 460, 461, 462, 463, 464, 465, 469, 470, 471, 474,
            475, 476, 481, 482, 483, 485, 486, 487, 489, 492, 494, 498, 499, 527, 538, 540, 541, 542, 543, 544, 548,
            549, 551, 552, 555, 557, 560, 570, 571, 572, 573, 574, 575, 576, 577, 578, 580, 582, 591, 592, 593, 1172,
            1173, 1202, 1427, 1552, 1558,
        ]
    private static let drawBits = 24

    let rooms: Int
    let songs: [Int]
    private var random = ReferenceRandom()

    init(rooms: Int, songs: [Int]) {
        self.rooms = rooms
        self.songs = songs
    }

    static func digest(of flags: Set<Int>) -> UInt32 {
        self.flags.reduce(2_166_136_261) { ($0 ^ (flags.contains($1) ? 1 : 0)) &* 16_777_619 }
    }

    mutating func next() -> MusicScene {
        var set = Set<Int>(), draw = 0
        for (index, flag) in Self.flags.enumerated() {
            if index.isMultiple(of: Self.drawBits) { draw = random.next() }
            if draw >> (index % Self.drawBits) & 1 == 1 { set.insert(flag) }
        }

        let room = random.next() % rooms
        var scene = MusicScene(flags: set, song: songs[random.next() % songs.count])
        scene.room = room
        let scale = random.next()
        scene.position.x = (random.next() % 0x200000 - 0x100000) >> (scale & 3)
        scene.position.z = (random.next() % 0x200000 - 0x100000) >> (scale >> 2 & 3)
        scene.position.y = random.next() % 32768 - 24576
        scene.boss.health = random.next() % (4000 << 12) - 100 << 12
        scene.boss.height = random.next() % 16384 - 8192
        apply(random.next(), to: &scene)
        for layer in 0..<4 {
            let isFull = random.next() & 1 == 1, volume = random.next() % 4096
            scene.volumes[layer] = isFull ? 4096 : volume
        }
        return scene
    }

    private mutating func apply(_ bits: Int, to scene: inout MusicScene) {
        func bit(_ index: Int) -> Bool { bits >> index & 1 == 1 }

        scene.allowsFlashlight = bit(0)
        scene.boss.isHit = bit(1)
        scene.boss.isOpen = bit(2)
        scene.isSounding = bit(3)
        scene.hasExaminationRoomKey = bit(4)
        scene.comesFromSaving = bit(6)
        scene.screen =
            switch bits >> 7 & 3 {
            case 0: .game
            case 1: .inventory(isClosing: bit(5))
            case 2: .status
            default: .save(isFadingOut: Self.isFadingOut(bits >> 9 & 7))
            }
        scene.raw = 100 + random.next() % 200
        scene.elapsed = bit(12) ? scene.raw : 0
    }

    /// `ScreenFadeState_FadeOutStart` until the picture starts to come back.
    private static func isFadingOut(_ state: Int) -> Bool { (2..<6).contains(state) }
}

extension MusicCue {
    /// The cue as one number: bit 0 for the song, bits 1...7 for the layers and one for every special wish.
    fileprivate var bits: Int {
        let wishes = [ignoresRadio, endsSong, ignoresMenus, isLowered, startsAtOnce]
        return wishes.enumerated().reduce(layers.reduce(hasSong ? 1 : 0) { $0 | 1 << $1 }) { bits, wish in
            wish.element ? bits | 1 << (8 + wish.offset) : bits
        }
    }
}

private func answers(_ reference: RuleReference, map: MapName, count: Int) -> [[Int]] {
    var rule = MapRules.rule(for: map)
    var situations = RuleSituations(rooms: reference.rooms, songs: reference.songs)

    return (0..<count).map { _ in
        var scene = situations.next()
        let song = reference.picksSong ? rule.song(in: &scene) ?? 0 : -1
        let cue = rule.cue(in: &scene)
        return [song, cue.bits, cue.fadeSpeed] + cue.limits + [Int(RuleSituations.digest(of: scene.flags))]
    }
}

@Test(arguments: ruleReferences)
private func rulesAnswerLikeTheDisc(reference: RuleReference) {
    for map in reference.maps {
        #expect(
            ReferenceDigest.of(answers(reference, map: map, count: 300).joined()) == reference.digest, "\(map.file)")
    }
}

@Test func everyMapHasAReference() {
    #expect(Set(ruleReferences.flatMap(\.maps)) == Set(MapName.all) && MapName.all.count == 43)
}

// The same interpreter runs `Bgm_LayersUpdate` for 1500 frames of random requests: layers, fades, limits, the
// radio, a menu, another song and Harry's death. The digest covers the volumes of every frame.
@Test func layersFollowTheDisc() {
    #expect(ReferenceDigest.of(layerRun(frames: 1500).joined()) == 0xc800_41ef_141c_2d8e)
}

private func layerRun(frames: Int) -> [[Int]] {
    let fades = [409, 819, 1024, 4096, 8192, 983_040]
    var random = ReferenceRandom(), layers = MusicLayers(), scene = MusicScene(flags: [], song: 3)
    var cue = MusicCue(.silence, fadeSpeed: 0), isChanging = false

    return (0..<frames).map { frame in
        if frame.isMultiple(of: 25) {
            let bits = random.next()
            var flags = MusicFlags(rawValue: bits & 0xfe)
            if bits >> 8 & 3 == 0 { flags.insert(.silence) }
            if bits >> 10 & 3 == 0 { flags.insert(.ends) }
            if bits >> 12 & 1 == 1 { flags.insert(.ignoresRadio) }
            if bits >> 13 & 7 == 0 { flags.formIntersection(.ignoresRadio) }
            let fade = fades[random.next() % fades.count]
            let limits = (0..<8).map { _ in
                let value = random.next()
                return value & 3 != 0 ? 128 : (value >> 2) % 256
            }
            cue = MusicCue(flags, fadeSpeed: fade, limits: limits)

            let state = random.next()
            cue.isLowered = state & 7 == 1
            scene.isInMenu = state >> 3 & 3 == 0
            isChanging = state >> 5 & 15 == 0
            scene.isDead = state >> 9 & 7 == 0
        }
        scene.raw = 100 + random.next() % 200
        layers.update(cue, in: scene, isChanging: isChanging)
        return [layers.isSounding ? 1 : 0] + layers.volumes + (layers.mix?.layers.dropFirst() ?? [0, 0, 0, 0, 0, 0, 0])
            + [layers.mix?.sequence ?? -1]
    }
}
