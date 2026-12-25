import SH1Assets

extension MeleeSweep {
    /// g_Items_WeaponAttackInfos. Contacts include hitStartKeyframe +
    /// hitKeyframeCount. Ranges, size and shock are in PS1 Q12 units.
    struct Attack: Equatable, Sendable {
        /// Weapon numbers of the rows for Harry's own attacks. A tap, a hold and a chained swing are ten rows apart.
        private static let gasTools: Set = [2, 5], blades: Set = [0, 6, 7]
        private static let inputs = 10, weaponRows = 0..<28

        let rawValue, damage, bloodSize, shock: Int
        let window, range: ClosedRange<Int>
        let size: SIMD3<Int>

        init(
            _ id: Int, _ window: ClosedRange<Int>, damage: Int, blood: Int, shock: Int,
            range: ClosedRange<Int>, size: SIMD3<Int>
        ) {
            rawValue = id
            self.window = window
            self.damage = damage
            bloodSize = blood
            self.shock = shock
            self.range = range
            self.size = size
        }

        /// AttackInfoType_Slash. It does not stop on what it hits. Enemies keep a slash of their own.
        var isSlash: Bool { isGasPowered || isRow(of: Self.blades) }
        /// The chainsaw and the rock drill.
        var isGasPowered: Bool { isRow(of: Self.gasTools) }

        var limits: (min: Int, length: Int, size: SIMD3<Int>) {
            (range.lowerBound, range.upperBound - range.lowerBound, size)
        }

        static let light = Self(
            1, 7...11, damage: 70, blood: 3, shock: 4096,
            range: -409...4096, size: [1638, 2048, 1228])
        static let heavy = Self(
            11, 12...18, damage: 90, blood: 4, shock: 4096,
            range: -409...4096, size: [1638, 819, 1228])
        static let chained = Self(
            21, 5...8, damage: 50, blood: 3, shock: 4096,
            range: -409...4096, size: [1638, 2048, 1228])
        static let drill = Self(
            2, 4...10, damage: 200, blood: 1, shock: 4096,
            range: 2457...4096, size: [2048, 2048, 1228])
        static let kick = Self(
            8, 13...20, damage: 100, blood: 2, shock: 1024,
            range: 0...2048, size: [819, 1228, 1638])
        static let stomp = Self(
            9, 8...13, damage: 100, blood: 3, shock: 0,
            range: 0...409, size: [819, 1228, 1638])
        static let bite = Self(
            43, 8...10, damage: 10, blood: 2, shock: 1024,
            range: 409...1638, size: [1228, 1228, 0])

        private func isRow(of weapons: Set<Int>) -> Bool {
            Self.weaponRows.contains(rawValue) && weapons.contains(rawValue % Self.inputs)
        }
    }
}

/// HARRY_WEAPON_ANIM_INFOS 0–49. Each weapon links into the same
/// five statuses. The chain input interval is half-open and independent
/// of the hit interval. Knife lowering starts two keys after ready.
struct MeleeWeapon: Sendable {
    struct Clip: Sendable {
        let keys: ClosedRange<Int>
        let rate: Int

        init(_ keys: ClosedRange<Int>, _ rate: Int) {
            self.keys = keys
            self.rate = rate
        }
    }

    struct Swing: Sendable {
        let clip: Clip
        let attack: MeleeSweep.Attack

        init(_ keys: ClosedRange<Int>, _ rate: Int, _ attack: MeleeSweep.Attack) {
            clip = Clip(keys, rate)
            self.attack = attack
        }
    }

    let ready, lower: Clip
    let chain: Range<Int>
    let light, heavy, follow: Swing

    // Rows 50...63 and Player_CombatAnimUpdate 2766–2769.
    static let chainsaw = Self(
        ready: Clip(568...583, 15), lower: Clip(638...649, -35), chain: 624..<630,
        light: Swing(
            619...637, 14,
            .init(
                5, 6...11, damage: 250, blood: 2, shock: 1024,
                range: 409...4096, size: [2048, 2048, 1638])),
        heavy: Swing(
            584...602, 16,
            .init(
                15, 6...15, damage: 250, blood: 2, shock: 1024,
                range: 409...4096, size: [2048, 2048, 1638])),
        follow: Swing(
            603...618, 14,
            .init(
                25, 4...9, damage: 250, blood: 2, shock: 1024,
                range: 409...4096, size: [2048, 2048, 1638])))

    static let pipe = Self(
        ready: Clip(568...579, 45), lower: Clip(568...579, -40), chain: 642..<648,
        light: Swing(637...659, 20, .light), heavy: Swing(584...613, 25, .heavy),
        follow: Swing(614...634, 16, .chained))

    static let knife = Self(
        ready: Clip(568...575, 30), lower: Clip(568...577, -40), chain: 613..<619,
        light: Swing(
            613...629, 16,
            .init(
                0, 3...6, damage: 130, blood: 2, shock: 0,
                range: 409...1638, size: [2048, 2048, 819])),
        heavy: Swing(
            581...595, 20,
            .init(
                10, 0...4, damage: 120, blood: 2, shock: 0,
                range: 819...2048, size: [1228, 1228, 819])),
        follow: Swing(
            596...611, 16,
            .init(
                20, 1...5, damage: 130, blood: 2, shock: 0,
                range: 409...1638, size: [1638, 1638, 819])))

    static let hammer = Self(
        ready: Clip(568...579, 40), lower: Clip(568...579, -35), chain: 642..<648,
        light: Swing(
            637...659, 18,
            .init(
                4, 7...11, damage: 280, blood: 3, shock: 4096,
                range: 819...4915, size: [1638, 2048, 1228])),
        heavy: Swing(
            584...613, 22,
            .init(
                14, 12...18, damage: 360, blood: 4, shock: 5120,
                range: 819...4915, size: [1638, 819, 1228])),
        follow: Swing(
            614...634, 16,
            .init(
                24, 4...8, damage: 200, blood: 3, shock: 4096,
                range: 819...4915, size: [1638, 2048, 1228])))

    static let axe = Self(
        ready: Clip(568...577, 25), lower: Clip(568...577, -35), chain: 618..<625,
        light: Swing(
            616...635, 20,
            .init(
                7, 6...9, damage: 240, blood: 2, shock: 0,
                range: 1638...1638, size: [1228, 1638, 2048])),
        heavy: Swing(
            579...598, 20,
            .init(
                17, 6...10, damage: 270, blood: 2, shock: 0,
                range: 1638...1638, size: [1638, 1638, 2048])),
        follow: Swing(
            599...615, 18,
            .init(
                27, 2...6, damage: 160, blood: 2, shock: 0,
                range: 1638...1638, size: [1228, 1638, 2048])))

    static let katana = Self(
        ready: Clip(568...579, 30), lower: Clip(568...579, -35), chain: 612..<619,
        light: Swing(
            615...625, 16,
            .init(
                6, 0...6, damage: 1000, blood: 2, shock: 0,
                range: 409...4915, size: [1638, 1638, 1638])),
        heavy: Swing(
            580...597, 25,
            .init(
                16, 7...13, damage: 1000, blood: 2, shock: 0,
                range: 409...4915, size: [1638, 1638, 1638])),
        follow: Swing(
            598...611, 16,
            .init(
                26, 2...7, damage: 1000, blood: 2, shock: 0,
                range: 409...4915, size: [1638, 1638, 1638])))
}

extension Weapon {
    var melee: MeleeWeapon? {
        switch self {
        case .chainsaw: .chainsaw
        case .pipe: .pipe
        case .knife: .knife
        case .hammer: .hammer
        case .axe: .axe
        case .katana: .katana
        case .handgun, .rifle, .shotgun, .blaster, .drill: nil
        }
    }
}
