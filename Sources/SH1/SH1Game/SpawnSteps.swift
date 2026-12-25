import SH1Assets

// The steps with which the rows of the maps begin their enemies.

extension StalkerControl.Spawn {
    init?(step: Int) {
        switch step {
        case 3: self = .hunting
        case 6: self = .relentless
        case 7: self = .strolling
        case 8: self = .harmless
        case 11: self = .swiping
        default: return nil
        }
    }
}

extension ScratcherState {
    init?(spawnStep: Int) {
        switch spawnStep {
        case 3: self = .overheadIdle
        case 6: self = .groundIdle
        case 7, 14: self = .groundPatrol
        case 9: self = .overheadWait
        default: return nil
        }
    }
}

/// Steps 1 through 27 name a walk, a head and a palette, each out of three.
extension PuppetControl.Spawn {
    fileprivate static let looks = 9

    init?(step: Int) {
        let walk = (step - 1) / Self.looks
        guard step > 0, Self.allCases.indices.contains(walk) else { return nil }

        self = Self.allCases[walk]
    }
}

extension PuppetLook {
    /// Of a Nurse. All Doctors look alike.
    init(step: Int) {
        let look = (step - 1) % PuppetControl.Spawn.looks
        self.init(head: look / 3, palette: look % 3)
    }
}

extension CreeperControl {
    static let steps: Set<Int> = [3, 12, 13]
}

extension Bloodsucker {
    /// One for each of the three worms.
    static let steps = 18...20
}
