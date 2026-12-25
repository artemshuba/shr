import SH1Assets

/// The weapons among the things of the inventory. An encounter keeps them and their rounds.
extension StoryItem {
    /// By `e_InvItemId`.
    private static let weapons: [Int: Weapon] = [
        128: .knife, 129: .pipe, 130: .drill, 132: .hammer, 133: .chainsaw, 134: .katana, 135: .axe,
        160: .handgun, 161: .rifle, 162: .shotgun, 163: .blaster,
    ]
    private static let magazines: [Self: Weapon] = [
        .handgunBullets: .handgun, .rifleShells: .rifle, .shotgunShells: .shotgun,
    ]

    var weapon: Weapon? { Self.weapons[rawValue] }
    /// The weapon that it loads. Nil for everything but ammunition.
    var ammunition: Weapon? { Self.magazines[self] }

    /// The weapon as a thing.
    init?(_ weapon: Weapon) {
        guard let number = Self.weapons.first(where: { $0.value == weapon })?.key else { return nil }

        self.init(rawValue: number)
    }

    /// The ammunition of a weapon as a thing.
    init?(roundsFor weapon: Weapon) {
        guard let item = Self.magazines.first(where: { $0.value == weapon })?.key else { return nil }

        self = item
    }
}
