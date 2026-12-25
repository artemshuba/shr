import Foundation
@testable import SH1Assets
import SH1TestSupport
import simd
import Testing

/// What the tables and functions of every map say, read from the disc.
@Suite(.needsDisc)
struct MapStoryTests {
    /// - Parameter code: Such as `1_02`.
    private static func map(_ code: String) throws -> MapScene {
        let location = try #require(Location(code: code))
        return try TestDisc.map(location)
    }

    static let maps = Location.all.filter { !$0.hasOwnStory }
    /// The rings and the ball of the boiler room move, and so belong to `MapProp`. The disc has no model for the last.
    private static let otherModels: Set<String> = ["SPHERE_H", "WHEEL_HI", "PAD_NEAR"]

    /// Every map has a scene, a story and models for what its functions put into it.
    @Test(arguments: maps)
    func everyMapLoads(_ location: Location) throws {
        let map = try TestDisc.map(location), story = try #require(map.story)
        #expect(map.sectors.isEmpty == (location == .boilerRoom))
        #expect(map.triangles > 0 && !map.cameraZones.isEmpty && !story.events.isEmpty)
        #expect(story.answers.count == 2 && !story.tips.isEmpty)

        let world = story.code.surroundings(in: MapSituation())
        #expect(story.lights(world.lights) != nil)
        for object in world.objects where (map.objects?.batches(of: object) ?? []).isEmpty {
            #expect(Self.otherModels.contains(object.model.trimmingCharacters(in: .whitespaces)))
        }
    }

    /// Everything that a row lets Harry find has a model.
    @Test(arguments: maps)
    func everyThingHasAModel(_ location: Location) throws {
        let story = try #require(try TestDisc.map(location).story)
        for event in story.events where !story.sceneRows.contains(event.row) {
            let situation = MapSituation(flags: event.requiredFlag == 0 ? [] : [event.requiredFlag])
            let item: StoryItem? =
                switch story.action(of: event, in: situation)?.scene {
                case .item(let number, _, _, _): StoryItem(rawValue: number)
                case .supply(let supply, _): supply.item
                default: nil
                }
            guard let item else { continue }

            #expect(story.item(item) != nil, "\(location.title) row \(event.row)")
        }
    }

    /// GameFs_UniqueItemModelLoad. Some things look like others, and the numbers of the weapons are out of order.
    @Test func modelsOfTheThings() throws {
        let library = try TestDisc.library()
        let files = [
            32: "21", 33: "20", 34: "22", 75: "4B", 87: "4D", 88: "56", 103: "6A", 104: "67", 130: "85", 132: "82",
            133: "83", 134: "86", 135: "84", 160: "A0", 192: "C0", 224: "E0",
        ]
        for (item, file) in files {
            #expect(try library.path(ofFile: library.program.modelFile(ofItem: item)) == "ITEM/UNQ\(file).TMD")
        }
    }

    /// D_800A9074: the picture of the last things begins in the middle of its page.
    @Test(arguments: [88, 119, 120, 121, 130, 134, 163, 226]) func colorsOfTheLastThings(_ item: Int) throws {
        let library = try TestDisc.library()
        let model = try ItemModel(StoryItem(rawValue: item), map: Location.cafe.name, in: library)
        #expect(model.picture.width == 128)
        // Before the shift every corner lay behind the right edge.
        #expect(Set(model.corners.map(\.uv.x)).count > 1 && model.corners.allSatisfy { $0.uv.x < 1 })
    }

    /// Every map but the first can be reached, and Harry stands on its ground then.
    @Test func everyMapHasAnEntrance() throws {
        let library = try TestDisc.library()
        for location in Location.all {
            #expect((try library.entrance(of: location.name) == nil) == (location == .opening), "\(location.title)")
        }
    }

    /// `SPEED_ZONES_THR` and the rooms, which have a zone only here and there.
    @Test func paceOfTheTown() throws {
        let opening = try TestDisc.map(.opening).runZones, town = try TestDisc.map(.town).runZones
        #expect(opening.pace(at: .zero) == .normal && town.pace(at: .zero) == .fast)
        #expect(town.pace(at: [-200, -300]) == .normal && town.pace(at: [0, -267.5]) == .slow)
        #expect(town.pace(at: [280, 0]) == .fast && town.pace(at: [280.1, 0]) == .slow)

        let zones = try Self.map("1_01").runZones
        #expect(zones.pace(at: [-60, -60]) == .normal && zones.pace(at: [20, -60]) == .slow)
        #expect([RunZones.Pace.slow, .normal, .fast].map(\.limit) == [14336, 16384, 20480])
    }

    /// `collisionTriggers`: only the maps in the open have any.
    @Test func ceilingsOfTheStreets() throws {
        let expected = ["0_00": 176, "0_01": 176, "2_00": 176, "2_02": 83, "4_02": 1, "4_03": 1, "4_05": 1, "5_01": 17]
        for (code, count) in expected {
            #expect(try Self.map(code).ceilings.count == count, "\(code)")
        }
        #expect(try Self.map("1_01").ceilings.isEmpty)
    }

    /// Sd_AmbienceControl
    @Test func ambienceOfTheLaterTown() throws {
        let overlay = try TestDisc.library().file(LaterTown.map.file)
        func ambience(after flags: Set<Int>) throws -> Int {
            var overlay = overlay
            LaterTown.setAmbience(in: &overlay, after: flags)
            return try SoundCatalog.MapHeader(overlay: overlay).ambience
        }
        #expect(try ambience(after: []) == 4 && ambience(after: [1, 134]) == 4)
        #expect(try ambience(after: [133]) == 11 && ambience(after: [181]) == 11)
    }

    /// The lights that stand in a map, from the functions of its world.
    @Test func lampsOfTheMaps() throws {
        let end = try #require(try Self.map("7_03").story)
        let lamp = try #require(end.code.surroundings(in: MapSituation()).lamp)
        #expect(simd_distance(lamp.position, [139.7, 4.5, 98.1]) < 0.01)
        #expect(try Self.map("1_01").story?.code.surroundings(in: MapSituation()).lamp == nil)
    }

    /// A movie at the beginning of a map. All others belong to scenes.
    @Test func moviesOfTheMaps() throws {
        let withMovie = try Self.maps.filter { MapStory.firstMovie(in: try TestDisc.map($0).events) != nil }
        #expect(withMovie == ["1_06", "2_01", "7_00"].compactMap(Location.init(code:)))
    }

    /// A question may bring its own answers. The school has one with three, and the last of them leaves.
    @Test func questionsBringTheirAnswers() throws {
        let code = try #require(Location(code: "1_02")), story = try #require(try TestDisc.map(code).story)
        let prompts = (0..<100).compactMap(story.question)
        #expect(prompts.contains { $0.count == 3 && $0.answers?.allSatisfy { !$0.isEmpty } == true })
        #expect(prompts.contains { $0.answers == nil && $0.count == 2 })
    }

    @Test func scenesOfTheTownHaveVoices() throws {
        let story = try #require(try TestDisc.map(.town).story), sketchbook = 4173
        #expect(story.voice(sketchbook) != nil)
    }
}
