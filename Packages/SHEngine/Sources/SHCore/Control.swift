/// Physical bindings live in the host. The same controls drive both camera modes.
public enum Control: Sendable, Hashable {
    case forward, backward, left, right, stepLeft, stepRight, farView
}

extension Set where Element == Control {
    public func axis(_ positive: Control, _ negative: Control) -> Float {
        (contains(positive) ? 1 : 0) - (contains(negative) ? 1 : 0)
    }
}
