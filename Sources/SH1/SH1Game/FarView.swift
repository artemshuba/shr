/// What the view button does.
enum FarView: Sendable {
    /// The camera looks at what lies in front of Harry.
    case ahead
    /// It looks through his eyes, `extraViewMode`.
    case selfView
    /// The same, in a place where the original does not allow it.
    case nothing
}
