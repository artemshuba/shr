/// How a map lights its enemies. The original asks for darkness and for permission to use the flashlight.
enum EnemyLight: CaseIterable, Sendable {
    /// Daylight, no flashlight allowed. The practice street.
    case day
    /// A dark map with the flashlight on.
    case lamp
    /// The same map with the flashlight off.
    case dark
}
