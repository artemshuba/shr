import SH1Assets

/// What func_800E636C puts into the picture. The horses stay at their places, and everything around them turns.
extension MerryGoRound {
    /// The wall and the columns go around it with the floor 1 m under the ground.
    private static let foundation = 4096
    /// The stripes are 11.25° ahead of the wall.
    private static let stripeLead = 128
    private static let fences = 8, columns = 4
    /// The gate is the first piece of the fence, and stands higher by 0.3 m.
    private static let gateLift = 1228

    /// - Parameter horses: The outer ones first.
    func parts(horses: [MonsterCybilAssets.Horse]) -> [MovingPart] {
        let middle = SIMD3(Self.center.x, 0, Self.center.y), low = middle &+ [0, Self.foundation, 0]
        var parts = [
            MovingPart(.carouselWall, at: low, yaw: angle),
            MovingPart(.carouselStripes, at: low, yaw: angle + Self.stripeLead),
        ]
        parts += horses.enumerated().map { index, horse in
            MovingPart(
                horse.isOuter ? .outerHorse : .innerHorse,
                at: middle &+ [horse.place.x, height(ofHorse: index), horse.place.y], yaw: horse.turn)
        }
        parts += (0..<Self.fences).map { index in
            let yaw = angle + 1024 + index * 4096 / Self.fences
            return index == 0
                ? MovingPart(.carouselGate, at: middle &- [0, Self.gateLift, 0], yaw: yaw)
                : MovingPart(.carouselFence, at: middle, yaw: yaw)
        }
        parts += (0..<Self.columns).map { index in
            MovingPart(.carouselColumn, at: middle, yaw: angle + index * 4096 / Self.columns)
        }
        return parts
    }
}
