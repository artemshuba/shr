import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The part of the streets that the original has in memory, and what it means for the birds. Measured on PAL SLES-01514
/// in PCSX-Redux, with places on the axes of the original.
@Suite(.needsDisc)
struct LoadedSectorsTests {
    /// `activeChunks` while Harry stands somewhere.
    struct Spot: Sendable {
        let map: MapName
        let harry: SIMD2<Float>
        let sectors: [SIMD2<Int>]
    }

    /// One call of sharedFunc_800DD588 with a seed of its own.
    struct Arrival: Sendable {
        let seed: UInt32
        /// Q12
        let place: SIMD3<Int>
    }

    /// The middle of a sector is far enough from its edges to show what is loaded.
    private static let middle: Float = 20
    private static let town = MapName(2, 2)
    /// Harry looks along the X axis. Q12 and 4096 units a turn
    private static let harry = SIMD3(76430, 0, -20399), yaw = 1024
    /// Where a bird waits that has found no way in.
    private static let exile = SIMD3(281_230, -24576, 184_401)

    private static let spots = [
        Spot(map: MapName(2, 2), harry: [18.26, -4.98], sectors: [[0, -1], [0, 0]]),
        Spot(map: MapName(2, 2), harry: [1.5, -36], sectors: [[-1, -2], [0, -2], [-1, -1], [0, -1]]),
        Spot(map: MapName(2, 2), harry: [-110.5, 7], sectors: [[-4, -1], [-3, -1], [-4, 0], [-3, 0]]),
        Spot(map: MapName(4, 2), harry: [41.5, -13], sectors: [[0, -1], [0, 0], [1, 0]]),
        Spot(map: MapName(4, 2), harry: [-23, 14.5], sectors: [[-1, -1], [-1, 0]]),
        Spot(map: MapName(5, 1), harry: [-32.5, 28], sectors: [[-2, 0], [-1, 0]]),
        Spot(map: MapName(5, 1), harry: [-35.5, -44.7], sectors: [[-2, -2], [-1, -2], [-2, -1], [-1, -1]]),
    ]
    private static let arrivals = [
        Arrival(seed: 13, place: SIMD3(50, -8192, -49999)),
        Arrival(seed: 7932, place: exile),
        Arrival(seed: 15851, place: exile),
        Arrival(seed: 23770, place: SIMD3(14970, -8192, -74579)),
        Arrival(seed: 31689, place: SIMD3(2170, -8192, 14181)),
        Arrival(seed: 39608, place: SIMD3(1530, -8192, -53599)),
        Arrival(seed: 47527, place: SIMD3(550, -8192, 10481)),
        Arrival(seed: 55446, place: SIMD3(370, -8192, -50819)),
        Arrival(seed: 63365, place: exile),
        Arrival(seed: 71284, place: SIMD3(4130, -8192, -58899)),
        Arrival(seed: 79203, place: exile),
        Arrival(seed: 87122, place: SIMD3(2110, -8192, 14061)),
        Arrival(seed: 95041, place: exile),
        Arrival(seed: 102_960, place: exile),
        Arrival(seed: 110_879, place: exile),
        Arrival(seed: 118_798, place: exile),
    ]

    // MARK: - Sectors

    @Test(arguments: spots)
    func streetsAroundHarryAreLoaded(_ spot: Spot) throws {
        let scene = try TestDisc.map(Location(spot.map))
        var loaded = try #require(LoadedSectors(scene))
        loaded.follow(spot.harry * [1, -1], heading: 0, speed: 0)

        let found = scene.sectors.map(\.place).filter { loaded.hasGround(at: Self.center(of: $0)) }
        #expect(Set(found) == Set(spot.sectors), "\(spot.map) \(spot.harry)")
    }

    /// There is room for four. A new one takes the place of one that Harry has left.
    @Test func farSectorMakesRoom() throws {
        let scene = try TestDisc.map(Location(Self.town))
        var loaded = try #require(LoadedSectors(scene))
        loaded.follow([1.5, 36], heading: 0, speed: 0)
        #expect(loaded.hasGround(at: Self.center(of: SIMD2(0, -2))))

        loaded.follow([-110.5, -7], heading: 0, speed: 0)
        let found = scene.sectors.map(\.place).filter { loaded.hasGround(at: Self.center(of: $0)) }
        #expect(Set(found) == [SIMD2(-4, -1), SIMD2(-3, -1), SIMD2(-4, 0), SIMD2(-3, 0)])
    }

    /// The street comes into memory a little earlier when Harry runs to it.
    @Test func runningHarryIsAhead() throws {
        let scene = try TestDisc.map(Location(Self.town))
        let west = Self.center(of: SIMD2(-1, -1)), harry = SIMD2<Float>(18.26, 4.98)
        var standing = try #require(LoadedSectors(scene)), running = standing
        standing.follow(harry, heading: -.pi / 2, speed: 0)
        running.follow(harry, heading: -.pi / 2, speed: 5)
        #expect(!standing.hasGround(at: west) && running.hasGround(at: west))
    }

    /// The rooms of a building have no such rule here.
    @Test func roomsAreAlwaysThere() throws {
        #expect(LoadedSectors(try TestDisc.map(Location(MapName(1, 0)))) == nil)
    }

    // MARK: - Birds

    /// A bird comes from behind Harry only over streets that are loaded. Otherwise it waits far away.
    @Test func birdsArriveOverLoadedStreets() throws {
        let assets = try TestDisc.combatAssets(), scene = try TestDisc.map(Location(Self.town))
        var collision = TownCollision(map: scene)
        let place = CombatSpace.world(Self.harry)
        collision.loaded?.follow([place.x, place.z], heading: 0, speed: 0)
        let field = AirField(
            player: Self.harry, yaw: Self.yaw, collision: collision,
            ceilings: AirCeilings(collision.ceilings, around: Self.harry))

        for arrival in Self.arrivals {
            var random = CombatRandom(seed: arrival.seed), start = CombatRandom()
            var bird = AirScreamer(
                .glidingFromBehind, row: 0, species: .airScreamer, at: .zero, yaw: 0, field: field, assets: assets,
                random: &start)
            bird.arrive(.behind, .scratch, field: field, random: &random)
            #expect(bird.positionQ12 == arrival.place, "\(arrival.seed)")
        }
    }

    /// The place that a sector has on the axes of the renderer.
    private static func center(of sector: SIMD2<Int>) -> SIMD2<Float> {
        let corner = SIMD2(Float(sector.x), Float(sector.y)) * MapArea.sectorSize
        return (corner + middle) * [1, -1]
    }
}
