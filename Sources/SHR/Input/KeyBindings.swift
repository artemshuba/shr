import Carbon.HIToolbox
import SH1Assets
import SH1Game

/// Physical key positions, the same on every keyboard layout.
enum KeyBindings {
    static let weapons: [(code: Int, key: String, weapon: Weapon)] = [
        (kVK_ANSI_1, "1", .handgun), (kVK_ANSI_2, "2", .shotgun), (kVK_ANSI_3, "3", .pipe),
        (kVK_ANSI_4, "4", .rifle), (kVK_ANSI_5, "5", .knife), (kVK_ANSI_6, "6", .hammer),
        (kVK_ANSI_7, "7", .axe), (kVK_ANSI_8, "8", .katana), (kVK_ANSI_9, "9", .blaster),
        (kVK_ANSI_0, "0", .chainsaw), (kVK_ANSI_Minus, "-", .drill),
    ]

    /// These work only while a menu covers the world, except for the keys that open one.
    private static let menus: [Int: [PlayerAction]] = [
        kVK_ANSI_I: [.menu(.inventory)], kVK_Tab: [.menu(.inventory)], kVK_ANSI_M: [.menu(.map), .menu(.cancel)],
        kVK_ANSI_O: [.menu(.options)], kVK_UpArrow: [.menu(.up)], kVK_DownArrow: [.menu(.down)],
        kVK_LeftArrow: [.menu(.left)], kVK_RightArrow: [.menu(.right)], kVK_ANSI_Q: [.menu(.leftShoulder)],
        kVK_ANSI_E: [.menu(.rightShoulder)], kVK_Return: [.menu(.enter), .menu(.action)],
        kVK_Space: [.menu(.enter), .menu(.action)], kVK_Escape: [.menu(.cancel)],
    ]
    private static let shared: [Int: PlayerAction] = [
        kVK_ANSI_W: .move(.forward), kVK_ANSI_A: .move(.left), kVK_ANSI_S: .move(.backward),
        kVK_ANSI_D: .move(.right), kVK_ANSI_Q: .move(.stepLeft), kVK_ANSI_E: .move(.stepRight),
        kVK_ANSI_F: .move(.farView),
    ]
    private static let story: [Int: PlayerAction] = [
        kVK_Space: .skip, kVK_Return: .interact, kVK_Escape: .decline,
    ]
    private static let combat: [Int: PlayerAction] = {
        var actions: [Int: PlayerAction] = [
            kVK_Space: .attack, kVK_ANSI_Z: .aim, kVK_ANSI_R: .reload, kVK_ANSI_L: .flashlight,
            kVK_ANSI_LeftBracket: .previousWeapon, kVK_ANSI_RightBracket: .nextWeapon, kVK_Escape: .pause,
        ]
        for (code, _, weapon) in weapons { actions[code] = .select(weapon) }
        return actions
    }()

    /// One key can serve several moments, by ``PlayerAction/performed(of:)``.
    static func actions(for keyCode: UInt16) -> [PlayerAction] {
        (menus[Int(keyCode)] ?? []) + [shared, story, combat].compactMap { $0[Int(keyCode)] }
    }

    /// The key as the HUD prints it.
    static func label(for action: PlayerAction) -> String? {
        switch action {
        case .aim: "Z"
        case .attack: "Space"
        case .reload: "R"
        case .flashlight: "L"
        default: nil
        }
    }
}
