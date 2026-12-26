/// The controls of the pad: Options_ControllerMenu_Control.
package struct PadPage: Equatable, Sendable {
    package enum Row: Int, CaseIterable, Sendable { case exit, firstPreset, secondPreset, thirdPreset }

    /// `selectedEntries.preset`
    package private(set) var row = Row.exit
    /// `selectedEntries.action`
    package private(set) var action = PadAction.enter
    /// `g_ControllerMenu_IsOnActionsPane`
    package private(set) var isOnActions = false
    /// The action whose last button the player wanted to take. Its buttons are missing from this picture.
    package private(set) var refusing: PadAction?
    private(set) var isLeaving = false

    mutating func tick(_ pad: MenuPad, bindings: inout PadBindings) -> [MenuEffect] {
        refusing = nil
        var effects = [MenuEffect]()
        let way = pad.pulsedWay
        if isLeaving {
            // Only the sound of the directions is left.
        } else if isOnActions {
            effects += tickActions(pad, way: way, bindings: &bindings)
        } else {
            effects += tickRows(pad, way: way, bindings: &bindings)
        }

        if way != nil { effects.append(.call(.choice)) }
        return effects
    }

    private mutating func tickRows(
        _ pad: MenuPad, way: MenuButton?, bindings: inout PadBindings
    ) -> [MenuEffect] {
        if row == .exit, pad.hasClicked(.enter) || pad.hasClicked(.cancel) {
            isLeaving = true
            return [.call(.declines), .fade(.covers)]
        }
        if row != .exit, pad.hasClicked(.enter) {
            bindings = PadBindings.presets[row.rawValue - 1]
            return [.call(.accepts)]
        }
        if row != .exit, pad.hasClicked(.cancel) {
            row = .exit
            return [.call(.declines)]
        }

        let count = Row.allCases.count
        switch way {
        case .up: row = Row.allCases[(row.rawValue + count - 1) % count]
        case .down: row = Row.allCases[(row.rawValue + 1) % count]
        case .left, .right: isOnActions = true
        default: break
        }
        return []
    }

    private mutating func tickActions(
        _ pad: MenuPad, way: MenuButton?, bindings: inout PadBindings
    ) -> [MenuEffect] {
        let count = PadAction.allCases.count
        switch way {
        case .up: action = PadAction.allCases[(action.rawValue + count - 1) % count]
        case .down: action = PadAction.allCases[(action.rawValue + 1) % count]
        case .left, .right: isOnActions = false
        default:
            return PadButton.allCases.filter { pad.clickedPad.contains($0) && !$0.isDirection }.map { button in
                switch bindings.toggle(button, for: action) {
                case .accepted: return .call(.accepts)
                case .refused(let owner):
                    refusing = owner
                    return .call(.error)
                }
            }
        }
        return []
    }
}
