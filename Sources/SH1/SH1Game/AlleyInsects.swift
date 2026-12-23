import SHCore
import simd

/// The moths over the gurney in the alley, and the insects on the ground of its dead end. func_800CBFB0 and
/// func_800CC6E8, once per picture. ``shown`` moves them between two pictures.
package struct AlleyInsects: Sendable {
    package static let moths = 20
    package static let crawlers = 60
    /// Harry scares the insects on the ground from this many metres away.
    private static let scare: Float = 1
    /// They live while Harry is this close to the lamp or to the first group, as |x| + |z| in metres.
    private static let reach: Float = 40
    private static let framesPerSecond = 30
    /// One moth in this many turns back in each picture.
    private static let turningBack = 65
    /// The first moths always return to the lamp. The last may take the flame in Harry's hand instead.
    private static let loyal = (least: 10, spread: 10)
    /// A picture of the wings lasts for two of the game's.
    private static let wingPictures = 2

    /// In the disc's axes, in Q12 metres.
    private static let light = SIMD3<Int>(-1_056_768, -5_734, 999_834)
    private static let homes: [SIMD2<Int>] = [[-1_042_432, 903_168], [-1_021_542, 899_072], [-1_026_048, 891_699]]

    private var flying: [Moth] = []
    private var crawling: [Crawler] = []
    private var isActive = false
    private var pictures = 0
    private var remainder = 0
    private var random = CombatRandom()

    /// The insects at this moment, none far from them.
    package var shown: [Insect] {
        guard isActive else { return [] }

        let moths = flying.enumerated().map { index, moth in
            Insect(kind: .moth, position: scene(moth.place, moth.velocity), step: wings(index))
        }
        return moths
            + crawling.enumerated().map { index, crawler in
                let place = SIMD3(crawler.place.x, 0, crawler.place.y)
                let velocity = SIMD3(crawler.velocity.x, 0, crawler.velocity.y)
                return Insect(kind: .crawler, position: scene(place, velocity), step: wings(index))
            }
    }

    init() {
        flying = (0..<Self.moths).map { _ in Moth(around: Self.light, random: &random) }
        crawling = (0..<Self.crawlers).map { index in
            Crawler(home: Self.homes[index * Self.homes.count / Self.crawlers], random: &random)
        }
    }

    /// - Parameters:
    ///   - raw: Elapsed Q12 seconds. Zero while a message holds the world.
    ///   - flame: Harry's right hand, while he holds the lighter in it.
    mutating func update(raw: Int, player: SIMD2<Float>, flame: SIMD3<Float>?) {
        let place = SIMD2(Int(player.x * 4096), Int(-player.y * 4096))
        isActive = [SIMD2(Self.light.x, Self.light.z), Self.homes[0]].contains {
            Float(abs(place.x - $0.x) + abs(place.y - $0.y)) < Self.reach * 4096
        }
        guard isActive else { return }

        remainder += raw * Self.framesPerSecond
        while remainder >= 4096 {
            remainder -= 4096
            step(player: place, flame: flame)
        }
    }

    private mutating func step(player: SIMD2<Int>, flame: SIMD3<Float>?) {
        pictures += 1
        for index in crawling.indices {
            let way = crawling[index].place &- player
            let distance = simd_length(SIMD2(Float(way.x), Float(way.y))) / 4096
            crawling[index].step(player: player, isDisturbed: distance < Self.scare, random: &random)
        }

        let hand = flame.map { SIMD3(Int($0.x * 4096), Int(-$0.y * 4096), Int(-$0.z * 4096)) }
        for index in flying.indices {
            let turnsBack = random.rand16() % Self.turningBack == Self.turningBack - 1
            let isLoyal = index < Self.loyal.least + random.rand16() % Self.loyal.spread
            flying[index].step(
                index: index, turnsBack: turnsBack, light: isLoyal ? Self.light : hand ?? Self.light,
                random: &random)
        }
    }

    private func wings(_ index: Int) -> Int { (pictures / Self.wingPictures + index) % 4 }

    private func scene(_ place: SIMD3<Int>, _ velocity: SIMD3<Int>) -> SIMD3<Float> {
        let ahead = SIMD3<Float>(velocity) * Float(remainder) / 4096
        return (SIMD3<Float>(place) + ahead) / 4096 * [1, -1, -1]
    }
}
