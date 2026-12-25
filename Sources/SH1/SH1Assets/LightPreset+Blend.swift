/// func_8003F838: one light goes over to another.
extension LightPreset {
    /// Q12.
    private static let one = 4096, half = 2048
    /// The light from one side takes this part of the way at its end, and that of a lamp the rest.
    private static let sixth = 4096.0 / 6

    /// - Parameter share: How much of the other light there is, from 0 to 1.
    package func blended(with next: Self, share: Float) -> Self {
        let weight = Int((share * Float(Self.one)).rounded())
        // The two halves of the way.
        let early = min(Self.one, weight * 2), late = max(0, weight * 2 - Self.one)
        let old = environment, new = next.environment
        let fog = Self.fogWeights(from: old.hasFog, to: new.hasFog, weight: weight, early: early, late: late)
        let isLater = weight >= Self.half
        let beam = beam(to: next, weight: weight)

        return Self(
            environment: LightEnvironment(
                isDark: isLater ? new.isDark : old.isDark, spot: beam.spot,
                world: LightEnvironment.average(old.world, new.world, weight),
                tint: Self.average(old.tint, new.tint, weight),
                levelLimit: LightEnvironment.average(
                    old.levelLimit, new.levelLimit,
                    old.isDark == new.isDark ? weight : old.isDark ? late : early),
                hasFog: old.hasFog && !new.hasFog ? late < Self.one : new.hasFog,
                fogDistance: LightEnvironment.average(old.fogDistance, new.fogDistance, fog.distance),
                flare: LightEnvironment.average(old.flare, new.flare, old.flare == 0 ? late : early)),
            allowsFlashlight: isLater ? next.allowsFlashlight : allowsFlashlight,
            brightness: LightEnvironment.average(brightness, next.brightness, weight),
            isDirectional: beam.isDirectional,
            fog: Self.average(self.fog, next.fog, fog.color), snow: Self.average(snow, next.snow, weight),
            rain: Self.average(rain, next.rain, weight))
    }

    /// Fog appears in the first half of the way in its own color, and in reverse when it goes.
    private static func fogWeights(
        from old: Bool, to new: Bool, weight: Int, early: Int, late: Int
    ) -> (distance: Int, color: Int) {
        switch (old, new) {
        case (false, true): (early, late)
        case (true, false): (late, early)
        default: (weight, weight)
        }
    }

    /// A light from one side goes out before that of a lamp comes on, and the other way around.
    private func beam(to next: Self, weight: Int) -> (spot: Int, isDirectional: Bool) {
        let old = environment.spot, new = next.environment.spot, way = Double(weight)
        guard isDirectional != next.isDirectional else {
            return (LightEnvironment.average(old, new, weight), next.isDirectional)
        }

        let turn = isDirectional ? Self.sixth : Double(Self.one) - Self.sixth
        guard way >= turn else { return (LightEnvironment.average(old, 0, Int(way / turn * 4096)), isDirectional) }

        let rest = (way - turn) / (Double(Self.one) - turn)
        return (LightEnvironment.average(0, new, Int(rest * 4096)), next.isDirectional)
    }

    private static func average(_ a: SIMD3<Int>, _ b: SIMD3<Int>, _ weight: Int) -> SIMD3<Int> {
        SIMD3((0..<3).map { LightEnvironment.average(a[$0], b[$0], weight) })
    }
}
