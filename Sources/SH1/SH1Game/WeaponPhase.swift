/// The upper-body states of an armed Harry.
enum WeaponPhase {
    case lowered, raising, aiming, switching, priming, lowering, firing, swing, followThrough, heavy, reload

    var isSwing: Bool { self == .swing || self == .heavy || self == .followThrough }
    /// The weapon is up, so Harry looks for a target and holds it.
    var tracksTarget: Bool { self != .lowered && self != .lowering && self != .reload }
}
