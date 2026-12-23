/// The last step of Collision_HitAlphaGet, shared by moving bodies and rays.
enum HitFraction {
    /// The part of a step travelled before it reaches a body, 0...4096. `entry` is the distance along
    /// the step to the body's edge, Q8, and is negative if the step starts inside.
    ///
    /// The source stores the quotient in 16 bits and clamps it afterwards. A step shorter than an eighth
    /// of a negative `entry` can wrap to a positive fraction. The original then sees a contact ahead
    /// instead of an overlap.
    static func along(entry: Int, length: Int) -> Int {
        let stored = Int(Int16(truncatingIfNeeded: entry * 4096 / length))
        return min(4096, max(0, stored))
    }
}
