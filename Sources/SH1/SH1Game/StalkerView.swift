import SH1Assets

/// What one update tells a Stalker about Harry.
struct StalkerView {
    /// How a map lights its Stalkers. The original asks for darkness and
    /// for permission to use the flashlight.
    enum Light: Sendable {
        /// Daylight, no flashlight allowed. The practice street.
        case day
        /// A dark map with the flashlight on.
        case lamp
        /// The same map with the flashlight off.
        case dark
    }

    /// Native Q12 position.
    let point: SIMD3<Int>
    let yaw: Int
    /// StalkerForesight.lead
    let lead: SIMD2<Int>
    let noise: Int
    let light: Light
    let alive: Bool
    /// CharaFlag_Unk4. Enemies may not start an attack.
    let protected: Bool
    /// Another enemy holds Harry, or another Stalker is about to.
    let held: Bool
    /// attackReceived. Harry has yet to react to an attack, or is still in a hold.
    var struck = false
    let step: CombatStep

    var spot: SIMD2<Int> { [point.x, point.z] }
}
