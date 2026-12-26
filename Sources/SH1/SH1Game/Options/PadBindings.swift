/// The buttons of every action: `s_ControllerConfig`.
package struct PadBindings: Codable, Equatable, Sendable {
    /// What became of a button that the player pressed for an action.
    enum Change: Equatable { case accepted, refused(by: PadAction) }

    /// DEFAULT_CONTROLLER_CONFIGS of the PAL release: TYPE 1, TYPE 2 and TYPE 3.
    package static let presets: [Self] = [
        Self(
            aim: .rightTrigger, view: .leftTrigger, steps: (.leftShoulder, .rightShoulder), item: .select,
            map: .triangle),
        Self(
            aim: .rightShoulder, view: .leftShoulder, steps: (.leftTrigger, .rightTrigger), item: .select,
            map: .triangle),
        Self(
            aim: .rightTrigger, view: .leftTrigger, steps: (.leftShoulder, .rightShoulder), item: .triangle,
            map: .select),
    ]

    /// A bit for each button, for each action.
    private var flags: [UInt16]

    private init(aim: PadButton, view: PadButton, steps: (PadButton, PadButton), item: PadButton, map: PadButton) {
        flags = [UInt16](repeating: 0, count: PadAction.allCases.count)
        self[.enter] = [.start, .cross]
        self[.cancel] = [.triangle, .circle, .square]
        self[.skip] = [.start]
        self[.action] = [.cross]
        self[.aim] = [aim]
        self[.light] = [.circle]
        self[.run] = [.square]
        self[.view] = [view]
        self[.stepLeft] = [steps.0]
        self[.stepRight] = [steps.1]
        self[.pause] = [.start]
        self[.item] = [item]
        self[.map] = [map]
    }

    package init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        flags = try container.decode([UInt16].self)
        guard flags.count == PadAction.allCases.count else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not the bindings of a pad.")
        }
    }

    package private(set) subscript(action: PadAction) -> Set<PadButton> {
        get {
            let flags = flags[action.rawValue]
            return Set(PadButton.allCases.filter { flags & 1 << $0.rawValue != 0 })
        }
        set { flags[action.rawValue] = newValue.reduce(0) { $0 | 1 << $1.rawValue } }
    }

    package func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(flags)
    }

    package func actions(of button: PadButton) -> [PadAction] {
        PadAction.allCases.filter { self[$0].contains(button) }
    }

    /// Gives a button to an action, or takes it away: Options_ControllerMenu_ConfigUpdate.
    mutating func toggle(_ button: PadButton, for action: PadAction) -> Change {
        if self[action].contains(button) { return remove(button, from: action) }

        let owner: PadAction? =
            switch action {
            case .enter: self[.cancel].contains(button) ? .cancel : nil
            case .cancel: self[.enter].contains(button) ? .enter : nil
            case .skip: nil
            default: actions(of: button).first(where: \.isExclusive)
            }
        if let owner, case .refused(let owner) = remove(button, from: owner) { return .refused(by: owner) }

        self[action].insert(button)
        return .accepted
    }

    private mutating func remove(_ button: PadButton, from action: PadAction) -> Change {
        if action.needsButton && self[action] == [button] { return .refused(by: action) }

        self[action].remove(button)
        return .accepted
    }
}
