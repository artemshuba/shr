import AppKit
import Carbon.HIToolbox
import SH1Game
import SH1Rendering

/// Physical key positions, the same on every keyboard layout.
enum KeyBindings {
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
    /// The space bar stands for START, and Return for the cross.
    private static let story: [Int: [PlayerAction]] = [
        kVK_Space: [.accept, .skip], kVK_Return: [.accept, .interact], kVK_Escape: [.decline],
    ]
    private static let combat: [Int: PlayerAction] = [
        kVK_Space: .attack, kVK_ANSI_Z: .aim, kVK_ANSI_R: .reload, kVK_ANSI_L: .flashlight,
        kVK_ANSI_LeftBracket: .previousWeapon, kVK_ANSI_RightBracket: .nextWeapon, kVK_Escape: .pause,
        kVK_ANSI_1: .select(.handgun), kVK_ANSI_2: .select(.shotgun), kVK_ANSI_3: .select(.pipe),
        kVK_ANSI_4: .select(.rifle), kVK_ANSI_5: .select(.knife), kVK_ANSI_6: .select(.hammer),
        kVK_ANSI_7: .select(.axe), kVK_ANSI_8: .select(.katana), kVK_ANSI_9: .select(.blaster),
        kVK_ANSI_0: .select(.chainsaw), kVK_ANSI_Minus: .select(.drill),
    ]

    /// Together with Command.
    private static let presets: [Int: GraphicsPreset] = [kVK_ANSI_1: .original, kVK_ANSI_2: .enhanced]

    /// One key can serve several moments, by ``PlayerAction/performed(of:)``.
    static func actions(for keyCode: UInt16) -> [PlayerAction] {
        let key = Int(keyCode)
        return [menus[key], shared[key].map { [$0] }, story[key], combat[key].map { [$0] }].compactMap(\.self)
            .flatMap(\.self)
    }

    /// The graphics that a key chooses at any time, without the options.
    static func preset(for event: NSEvent) -> GraphicsPreset? {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        return modifiers == .command ? presets[Int(event.keyCode)] : nil
    }
}
