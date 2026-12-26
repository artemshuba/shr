/// What the player can give a button to: `e_InputAction`, in the order of `s_ControllerConfig`.
package enum PadAction: Int, CaseIterable, Sendable {
    case enter, cancel, skip
    case action, aim, light, run, view, stepLeft, stepRight, pause, item, map, option

    /// Whether the game cannot do without a button for it.
    var needsButton: Bool {
        switch self {
        case .enter, .cancel, .action, .aim, .item: true
        default: false
        }
    }
    /// Whether it shares a button with none of the others that are like it. The menus have buttons of their own.
    var isExclusive: Bool { rawValue >= Self.action.rawValue }
}
