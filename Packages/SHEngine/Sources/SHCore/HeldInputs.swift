/// Actions held down on any of several devices.
///
/// An action stays held until every device lets go of it, so releasing a key
/// does not cancel the same action on a controller.
public struct HeldInputs<Device: Hashable & Sendable, Action: Hashable & Sendable>: Sendable {
    private var holders: [Action: Set<Device>] = [:]

    public var actions: Set<Action> { Set(holders.keys) }

    public init() {}

    public func contains(_ action: Action) -> Bool { holders[action] != nil }

    /// Returns true when the action itself goes down or up.
    @discardableResult
    public mutating func set(_ action: Action, down: Bool, from device: Device) -> Bool {
        let wasHeld = contains(action)
        if down {
            holders[action, default: []].insert(device)
        } else if wasHeld {
            holders[action]?.remove(device)
            if holders[action]?.isEmpty == true { holders[action] = nil }
        }

        return contains(action) != wasHeld
    }

    public mutating func removeAll() {
        holders.removeAll()
    }

    public mutating func removeAll(where isDropped: (Action) -> Bool) {
        holders = holders.filter { !isDropped($0.key) }
    }
}
