import SH1Assets

/// How a bird begins, by the step in its row of the map: AirScreamer_Control_0 outside the café.
enum AirSpawn: Int, Sendable {
    /// Stands and waits until it sees Harry.
    case waiting = 1
    /// Walks around its post.
    case walking = 2
    /// Hovers around its post.
    case hovering = 3
    /// Comes to Harry from about 20 m away.
    case hoveringIn = 5
    case glidingIn = 6
    /// Comes from behind Harry.
    case glidingFromBehind = 7
    /// Eats from the ground.
    case feeding = 8
    case leading = 9
    /// A smaller bird, which a leader can also call.
    case helping = 10
    /// Comes along a street to the crossing in the middle of the town.
    case glidingAlongStreet = 11

    /// CharaSpawnFlag values that no row of the game uses have no counterpart here.
    init?(step: Int) { self.init(rawValue: step) }

    fileprivate var control: AirControl {
        switch self {
        case .waiting: .alertGround
        case .walking: .groundGuard
        case .hovering, .leading: .hoverGuard
        case .hoveringIn: .hoverPatrol
        case .glidingIn, .glidingFromBehind, .helping, .glidingAlongStreet: .glidePatrol
        case .feeding: .feeding
        }
    }

    /// The state step of the control.
    fileprivate var step: Int {
        switch self {
        case .waiting, .walking, .hovering, .leading, .feeding: 0
        case .hoveringIn, .glidingIn: AirArrival.around.rawValue
        case .glidingFromBehind: AirArrival.behind.rawValue
        case .helping: AirArrival.anywhere.rawValue
        case .glidingAlongStreet: AirArrival.alongStreet.rawValue
        }
    }

    fileprivate var motion: AirScreamerMotion {
        switch self {
        case .waiting: .standing
        case .walking: .walk
        case .hovering, .hoveringIn, .leading: .hover
        case .glidingIn, .glidingFromBehind, .helping, .glidingAlongStreet: .glide
        case .feeding: .biteEnd
        }
    }

    /// `field_E8_8`. The others take it from the number of their row.
    fileprivate var mode: Int? {
        switch self {
        case .waiting, .walking, .hovering, .hoveringIn: nil
        case .glidingIn, .glidingFromBehind, .helping, .leading, .glidingAlongStreet: 2
        case .feeding: 4
        }
    }

    fileprivate func role(at post: SIMD3<Int>) -> AirRole {
        switch self {
        case .waiting, .walking, .hovering, .feeding: .guarding(post)
        case .hoveringIn, .glidingIn, .glidingFromBehind, .helping, .glidingAlongStreet: .roaming
        case .leading: .leading(post)
        }
    }

    /// The chance that a dead bird comes back to its map, Q12: sharedFunc_800D3DFC.
    var returnChance: Int {
        switch self {
        case .waiting, .leading, .feeding: 0
        case .helping: 4096
        case .walking, .hovering: 1228
        case .hoveringIn, .glidingIn, .glidingFromBehind, .glidingAlongStreet: 2867
        }
    }
}

/// How a roaming bird finds the point it comes from. Its patrol begins with one of these steps.
enum AirArrival: Int {
    case around = 64
    case alongStreet = 65
    case behind = 66
    case anywhere = 67
}

extension AirScreamer {
    private static let leaderHealth = 4
    /// A helper lacks a quarter of its health.
    private static let helperLoss = 4

    /// A bird of a map.
    init(
        _ spawn: AirSpawn, row: Int, species: AirSpecies, at point: Vector, yaw: Int, field: AirField,
        assets: CombatAssets, random: inout CombatRandom
    ) {
        self.init(.standBite, species: species, at: point, yaw: yaw, field: field, assets: assets, random: &random)
        control = spawn.control
        step = spawn.step
        mode = spawn.mode ?? row % 3
        alert = row.isMultiple(of: 2)
        role = spawn.role(at: point)
        returnChance = spawn.returnChance
        timer = 0
        hasDetectedPlayer = false
        clock = AirPlayback(spawn.motion)

        switch spawn {
        case .leading: life = AirHealth(life.value * Self.leaderHealth)
        case .helping:
            life = AirHealth(life.value - life.value / Self.helperLoss)
            scale = .small
        default: break
        }
        if spawn == .leading { scale = .large }

        restoreBody()
    }
}
