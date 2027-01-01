import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

private let still = CameraPose(position: [0, 2, 0], yaw: 0, pitch: 0)

/// Particle_EnvironmentSet and WeatherParticle_SnowInit: the light kinds have half of the particles.
@Test func eachKindOfWeatherHasItsParticles() {
    func amounts(_ kind: MapClimate.Weather) -> [Int] {
        let weather = StreetWeather(kind)
        return [weather.drops, weather.flakes, weather.snowSpawns, weather.splashShift]
    }

    #expect(amounts(.none) == [0, 0, 3, 3])
    #expect(amounts(.lightSnow) == [0, 150, 1, 3])
    #expect(amounts(.heavySnow) == [0, 300, 3, 3])
    #expect(amounts(.lightRain) == [150, 0, 3, 5])
    #expect(amounts(.heavyRain) == [300, 0, 3, 5])
}

/// Particle_SoundUpdate: rain that has always been there has its full sound, and starts it at once.
@Test func steadyRainKeepsItsSound() {
    for (kind, level) in [(MapClimate.Weather.lightRain, 217), (.heavyRain, 179)] {
        var weather = StreetWeather(kind), levels = [Int?]()
        for _ in 0..<4 { weather.advance(raw: 137) { levels.append($0.rainAttenuation) } }
        #expect(levels == [0, level, level, level])
        #expect(weather.drops == StreetWeather(kind).drops)
    }
}

/// It rains before Harry comes into the room, and all drops are there already.
@Test func steadyRainIsUnderWay() {
    let weather = StreetWeather(.lightRain)
    var field = RainField(isUnderWay: true)
    for _ in 0..<2 { field.step(weather, camera: still) { _ in (0, 0) } }

    let drops = field.drops(at: 0)
    #expect(drops.count > 130 && drops.count <= 150)
    #expect(drops.contains { if case .splash = $0 { true } else { false } })
}

/// Particle_MovementUpdate over FloorType_11: a drop leaves a streak there. It stands still for a second and lasts 48
/// pictures. Only sharedFunc_800D0690_1_s03 lets it run down after that.
@Test func dropsRunDownWetSurfaces() {
    func lowest(runs: Bool) -> (height: Float, step: Int) {
        let weather = StreetWeather(.lightRain)
        var field = RainField(manner: runs ? .runningStreaks : []), height = Float.infinity, last = 0
        for _ in 0..<200 {
            field.step(weather, camera: still) { _ in (3, 11) }
            for case .streak(let from, let to, let step) in field.drops(at: 0) {
                #expect(from.x == to.x && from.y > to.y && from.y - to.y < 0.04)
                if step <= 31 { #expect(to.y == 3) }
                height = min(height, to.y)
                last = max(last, step)
            }
        }
        return (height, last)
    }

    // 4 × 4 × (1 + … + 17) Q12 units.
    let running = lowest(runs: true), standing = lowest(runs: false)
    #expect(running.step == 48 && abs(running.height - (3 - 2448.0 / 4096)) < 0.001)
    #expect(standing.step == 48 && standing.height == 3)
}

/// The original ends the last way of a drop at the height of zero. Over lower ground, such as that of a roof or under a
/// footbridge, it may not stretch the streak down to it.
@Test func dropsKeepTheirLengthOverLowGround() {
    let weather = StreetWeather(.heavyRain)
    var field = RainField(isUnderWay: true), longest: Float = 0, lowest = Float.infinity
    for _ in 0..<50 {
        field.step(weather, camera: still) { _ in (-5, 0) }
        for fraction: Float in [0, 0.5, 1] {
            for case .falling(let from, let to) in field.drops(at: fraction) {
                longest = max(longest, from.y - to.y)
                lowest = min(lowest, to.y)
            }
        }
    }
    // The first streak of a drop begins at the height where all of them do.
    #expect(longest > 0.1 && longest <= 2, "\(longest)")
    #expect(lowest > -1.5, "\(lowest)")
}

/// WeatherParticle_RainUpdate of MAP4_S02 has rings of its own on the water, FloorType_5. The next drop with the same
/// place in the buffer keeps the floor and so darkens the picture.
@Test func waterHasItsOwnRings() {
    func kinds(_ manner: RainField.Manner) -> (ripples: Set<Float>, isDark: Bool, splashes: Bool) {
        let weather = StreetWeather(.heavyRain)
        var field = RainField(manner: manner), ripples = Set<Float>(), isDark = false, splashes = false
        for _ in 0..<200 {
            field.step(weather, camera: still) { _ in (0, 5) }
            for drop in field.drops(at: 0) {
                switch drop {
                case .ripple(_, let step): ripples.insert(step)
                case .darkFalling: isDark = true
                case .splash: splashes = true
                case .falling, .streak: break
                }
            }
        }
        return (ripples, isDark, splashes)
    }

    let water = kinds(.ripples)
    #expect(water.ripples == Set((2...24).map(Float.init)) && water.isDark && !water.splashes)
    let plain = kinds([])
    #expect(plain.ripples.isEmpty && !plain.isDark && plain.splashes)
}

/// WeatherParticle_RainUpdate of MAP5_S00: single drops of an eighth of a metre fall slowly from the vault.
@Test func dropsFallFromTheVaultOfTheSewer() {
    func field(_ manner: RainField.Manner) -> (longest: Float, count: Int) {
        let weather = StreetWeather(.lightRain)
        var field = RainField(manner: manner), longest: Float = 0, count = 0
        for _ in 0..<100 {
            field.step(weather, camera: still) { _ in (0, 0) }
            for case .falling(let from, let to) in field.drops(at: 0) {
                longest = max(longest, from.y - to.y)
                count += 1
            }
        }
        return (longest, count)
    }

    #expect(RainField.Manner(.sewer) == [.runningStreaks, .drips])
    let drips = field(.drips), rain = field([])
    #expect(abs(drips.longest - 0.125) < 0.001 && rain.longest > 2 * drips.longest)
    #expect(drips.count > 0 && drips.count < rain.count, "\(drips.count) \(rain.count)")
}

/// The snow of MAP1_S06 falls from 10 m in a wider area and never lies on the ground.
@Test func theSnowOfTheSchoolLeavesNothingBehind() {
    let weather = StreetWeather(.heavySnow)
    var field = SnowField(manner: .school)
    for _ in 0..<200 { field.step(weather, camera: still) { _ in 0 } }

    let flakes = field.flakes
    #expect(flakes.count > 175 && flakes.allSatisfy { $0.brightness == 1 && $0.point.y > 0 })
    #expect(flakes.contains { $0.point.y > 9 })
    #expect(field.reach == 6 && SnowField().reach == 5)

    field.isPaused = true
    #expect(field.flakes.isEmpty)
}

@Suite(.needsDisc) struct RoomWeatherTests {
    /// `field_4_5` of the points behind the doors: the courtyard has weather of its own in both schools, and the way
    /// back inside ends it.
    @Test func doorsBringTheWeather() throws {
        func kinds(_ location: Location) throws -> Set<MapClimate.Weather> {
            let events = try TestDisc.map(location).events
            return Set(events.compactMap { if case .room(let entry) = $0.target { entry.weather } else { nil } })
        }

        #expect(try kinds(.school) == [.none, .lightSnow])
        #expect(try kinds(.otherSchool) == [.none, .lightRain])
        #expect(try kinds(.otherSchoolRoof) == [.none, .lightRain])
        #expect(try kinds(.schoolAfter).isEmpty)
    }

    /// GameBoot_NpcInit asks for the weather behind the door that Harry has used.
    @Test func itSnowsInTheCourtyard() throws {
        var world = try World(visiting: .school)
        #expect(world.weather == StreetWeather(.none) && !world.hasSnow)

        world.go(to: .lightSnow)
        #expect(world.weather.flakes == 150 && !world.snowflakes.isEmpty)

        world.go(to: .none)
        #expect(world.snowflakes.isEmpty)
    }

    @Test func itRainsInTheCourtyardOfTheNightmare() throws {
        var world = try World(visiting: .otherSchool)
        #expect(world.rainColor != nil)

        world.go(to: .lightRain)
        #expect(!world.raindrops.isEmpty && world.rainMix != nil)

        world.go(to: .none)
        #expect(world.raindrops.isEmpty && world.rainMix == nil)
    }

    /// func_800DA384 and func_800DD420 make the rain heavier: Particle_EnvironmentSet(6, 127).
    @Test func aSceneMakesTheRainHeavier() throws {
        var world = try World(visiting: .otherSchool)
        let row = try #require(world.map.events.first { $0.row == 11 }), slot = try #require(row.slot)
        world.beginProgram(row, slot: slot)
        world.advance(seconds: 0.1, controls: [], running: false)
        #expect(world.weather.drops == 300)
    }

    /// The bus and the store are the only rooms by day with a street behind their windows.
    @Test func theBusAndTheStoreShowTheStreet() throws {
        let map = try TestDisc.map(.townHouses), bus = SIMD2(-3, 0), store = SIMD2(-4, 0)
        let shown = map.sectors.map(\.place).filter { WindowView(from: $0, of: .townHouses) != nil }
        #expect(Set(shown) == [bus, store] && WindowView(from: bus, of: .schoolAfter) == nil)

        for place in shown {
            let view = try #require(WindowView(from: place, of: .townHouses))
            let sector = try #require(map.sectors.first { $0.place == place })
            let corners = map.batches[sector.batches].flatMap { $0.layers.values.flatMap { $0 } + $0.overlays }
            let (inside, outside) = view.split(corners)
            #expect(!inside.isEmpty && !outside.isEmpty && inside.count + outside.count == corners.count)
        }
    }

    /// WeatherParticle_Update of MAP2_S02 stops in one room and knows no walls.
    @Test func itSnowsInTheCenterButNotInTheShop() throws {
        #expect((0..<30).filter { !SnowWalls.open($0, of: .centralTown) } == [17])

        var world = try World(visiting: .centralTown)
        #expect(world.weather.flakes == 300 && !world.snowflakes.isEmpty && !world.isIndoors)

        let shop = SIMD2<Float>(-221, -108)
        world.player.place(at: shop, facing: 0, collision: world.collision)
        world.visit?.findRoom(at: shop)
        world.advance(seconds: 0.1, controls: [], running: false)
        #expect(world.visit?.room == 17 && world.snowflakes.isEmpty && world.isIndoors)
    }

    /// It rains in all of the other town but its shop, and only in one yard of the mall. Particle_SoundUpdate does not
    /// name the mall.
    @Test func itRainsInTheOtherTown() throws {
        #expect((0..<30).filter { !SnowWalls.open($0, of: .otherTown) } == [17])
        #expect((0..<30).filter { SnowWalls.open($0, of: .mall) } == [20])

        var town = try World(visiting: .otherTown)
        #expect(town.weather.drops == 300 && !town.raindrops.isEmpty && town.rainMix != nil && !town.isIndoors)
        let shop = SIMD2<Float>(-221, -108)
        town.player.place(at: shop, facing: 0, collision: town.collision)
        town.visit?.findRoom(at: shop)
        town.advance(seconds: 0.1, controls: [], running: false)
        #expect(town.visit?.room == 17 && town.raindrops.isEmpty && town.isIndoors)

        var mall = try World(visiting: .mall)
        #expect(mall.weather.drops == 300 && mall.raindrops.isEmpty && mall.rainMix == nil)
        // The wall of the mall keeps the drops out.
        let yard = SIMD2<Float>(130, -140)
        mall.player.place(at: yard, facing: 0, collision: mall.collision)
        mall.visit?.findRoom(at: yard)
        mall.advance(seconds: 2, controls: [], running: false)
        #expect(mall.visit?.room == 20 && !mall.raindrops.isEmpty)

        // Behind it is the first hall. The street begins on the other side.
        #expect(mall.isIndoors)
        mall.player.place(at: [136, -140], facing: 0, collision: mall.collision)
        #expect(!mall.isIndoors)
    }

    /// WeatherParticle_SystemUpdate of MAP1_S06 names four rooms with a window or a door to the snow.
    @Test func onlyFourRoomsOfTheSchoolShowItsSnow() {
        let rooms = (0..<30).filter { SnowWalls.open($0, of: .schoolAfter) }
        #expect(rooms == [9, 12, 13, 14])

        var walls = SnowWalls()
        walls.enter(14, of: .schoolAfter)
        #expect(walls.setback == 8 && walls.walls.count == 1)
        walls.enter(9, of: .schoolAfter)
        #expect(walls.setback == 0)
        // The snow stays on the far side of the glass.
        let inside = walls.place(of: SIMD2(58, 136) &* 4096, height: 0), outside = SIMD2(58, 138) &* 4096
        #expect(Set([inside, walls.place(of: outside, height: 0)]).count == 1)
    }

    /// WeatherParticle_SystemUpdate of MAP3_S00, S01 and S06 names five rooms with windows.
    @Test(arguments: [0, 1, 6])
    func onlyFiveRoomsOfTheHospitalShowItsSnow(section: Int) throws {
        let hospital = Location(MapName(3, section))
        #expect((0..<30).filter { SnowWalls.open($0, of: hospital) } == [3, 5, 8, 9, 11])
        #expect(hospital.hasSnow && !hospital.hasRain)
        #expect(!Location(MapName(3, 2)).hasWeather)

        // Room 5 has windows on two sides, and each of them sends back what is behind it.
        var walls = SnowWalls()
        walls.enter(5, of: hospital)
        let corner = walls.place(of: SIMD2(19, 14) &* 4096, height: 0)
        #expect(SIMD2<Double>(corner) / 4096 == [Double(Int(17.7 * 4096) * 2) / 4096 - 19, 16])
        #expect(walls.setback == 0)

        walls.enter(9, of: hospital)
        #expect(walls.place(of: SIMD2(101, 59) &* 4096, height: 0) == SIMD2(107, 59) &* 4096)
        #expect(walls.setback == 8)

        walls.enter(4, of: hospital)
        #expect(walls.walls.isEmpty && walls.setback == 0)
    }

    /// It drips in the sewer without a sound, it snows in the resort, and two rooms of the motel have a window.
    @Test func eachMapOfTheResortHasItsWeather() throws {
        #expect(Location.sewer.hasRain && !Location.sewer.hasRainSound && !Location.sewer.hasSnow)
        #expect(Location.resort.hasSnow && Location.motel.hasSnow && !Location(MapName(5, 2)).hasWeather)
        #expect((0..<30).filter { SnowWalls.open($0, of: .motel) } == [7, 8])

        let sewer = try World(visiting: .sewer)
        #expect(sewer.weather.drops == 150 && !sewer.raindrops.isEmpty && sewer.rainMix == nil)
        let resort = try World(visiting: .resort)
        #expect(resort.weather.flakes == 300 && !resort.snowflakes.isEmpty)
    }

    /// WeatherParticle_InitForMap of MAP6: the resort of the other world, and the sewer behind it.
    @Test func eachMapOfTheOtherResortHasItsWeather() throws {
        #expect(Location.otherResort.hasRain && Location.otherResort.hasSnow && !Location.otherResort.hasDrips)
        #expect(Location.otherSewer.hasDrips && !Location.otherSewer.hasSnow)
        #expect([Location.otherResort, .otherSewer].allSatisfy { !$0.hasRainSound })
        for index in [1, 2, 4, 5] { #expect(!Location(MapName(6, index)).hasWeather, "\(index)") }

        let sewer = try World(visiting: .otherSewer)
        #expect(sewer.weather.drops == 150 && !sewer.raindrops.isEmpty && sewer.rainMix == nil)

        // The rain begins with a scene. Whoever has seen it finds nothing else.
        let before = try World(visiting: .otherResort)
        #expect(before.weather.drops == 0 && before.weather.flakes > 0 && !before.snowflakes.isEmpty)
        let after = try World(visiting: .otherResort, flags: [402, 403])
        #expect(after.weather.drops == 300 && after.weather.flakes == 0)
        #expect(!after.raindrops.isEmpty && after.snowflakes.isEmpty && after.rainMix == nil)
    }

    /// WeatherParticle_Update of MAP5_S01 keeps the snow out from under two roofs, as long as Harry is near them.
    @Test func twoRoofsOfTheResortKeepTheSnowOut() {
        func walls(_ x: Double, _ z: Double) -> SnowWalls {
            var walls = SnowWalls()
            walls.follow(SIMD3(Int(x * 4096), 0, Int(z * 4096)), in: 0, of: .resort)
            return walls
        }

        for (harry, under) in [(SIMD2(28.0, -25.0), SIMD2(28, -20)), ([56, -72], [56, -69])] {
            let near = walls(harry.x, harry.y), flake = under &* 4096
            #expect(near.walls.count == 3 && near.place(of: flake, height: 0) != flake)
            let open = SIMD2(Int(harry.x), Int(harry.y)) &* 4096
            #expect(near.place(of: open, height: 0) == open)
        }
        #expect(walls(0, 0).walls.isEmpty)
    }

    @Test func itSnowsBehindTheWindowsOfTheHospital() throws {
        var world = try World(visiting: Location(MapName(3, 1)))
        #expect(world.weather.flakes == 150)

        for (place, room, snows) in [(SIMD2<Float>(101.5, -59), 9, true), ([59, -21], 13, false)] {
            world.player.place(at: place, facing: 0, collision: world.collision)
            world.visit?.findRoom(at: place)
            for _ in 0..<50 { world.advance(seconds: 0.02, controls: [], running: false) }
            #expect(world.visit?.room == room)
            #expect(world.snowflakes.isEmpty != snows)
        }
    }
}

extension World {
    /// Harry comes into a map of the story.
    fileprivate init(visiting location: Location, flags: Set<Int> = []) throws {
        let map = try TestDisc.map(location), entry = try #require(try TestDisc.library().entrance(of: location.name))
        self.init(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
        let save = StorySave(visiting: entry)
        restart(
            from: StorySave(
                flags: save.flags.union(flags), position: save.position, yaw: save.yaw, belongings: save.belongings,
                condition: save.condition))
        for _ in 0..<50 { advance(seconds: 0.02, controls: [], running: false) }
    }

    /// Harry goes through the first door to a room with this weather.
    fileprivate mutating func go(to weather: MapClimate.Weather) {
        let door = map.events.first { if case .room(let entry) = $0.target { entry.weather == weather } else { false } }
        guard let door else { return }

        let row = MapEvent(
            row: door.row, requiredFlag: 0, completeFlag: 0, transitionFlags: 0, target: door.target, trigger: .tick,
            activation: .automatic, sound: door.sound, song: door.song)
        play([row], flags: events.flags)
        for _ in 0..<150 { advance(seconds: 0.02, controls: [], running: false) }
    }
}
