import SH1Assets
import SH1Game
import Testing
@testable import SHR

/// What the command line can ask for.
struct StartArgumentsTests {
    @Test func places() throws {
        let school = try #require(Location(code: "1_01"))
        #expect(StartArguments(["SHR"]).location == nil)
        #expect(StartArguments(["SHR", "--cafe"]).location == .cafe)
        #expect(StartArguments(["SHR", "--town"]).location == .town)
        #expect(StartArguments(["SHR", "disc.bin", "--map", "1_01"]).location == school)
        #expect(StartArguments(["SHR", "--boiler-room"]).location == .boilerRoom)
        #expect(StartArguments(["SHR", "--mall"]).location == .mall)
        #expect(StartArguments(["SHR", "--roof"]).location == .roof)
        #expect(StartArguments(["SHR", "--carousel"]).location == .carousel)
        #expect(StartArguments(["SHR", "--incubator"]).location == .nowhere)
        #expect(StartArguments(["SHR", "--incubus"]).location == .nowhere)
    }

    /// Without a place the logos and the main menu come first.
    @Test func mainMenu() {
        #expect(StartArguments(["SHR", "disc.bin"]).location == nil && !StartArguments(["SHR"]).isCombat)
    }

    @Test func developerMode() {
        let start = StartArguments(["SHR", "--developer", "--roof"])
        #expect(start.isDeveloper && start.opponents == .floatstinger)
        #expect(!StartArguments(["SHR", "--roof"]).isDeveloper)
    }

    /// A number that names no map is passed over, and so is one that is missing.
    @Test(arguments: ["9_99", "1", "", "1_01_1", "school"]) func unknownMaps(_ code: String) {
        #expect(StartArguments(["SHR", "--map", code]).location == nil)
        #expect(StartArguments(["SHR", "--map"]).location == nil)
    }

    /// Two bosses share the last room.
    @Test func opponents() {
        #expect(StartArguments(["SHR", "--incubator"]).opponents == .monsterIncubator)
        #expect(StartArguments(["SHR", "--incubus"]).opponents == .incubus)
        #expect(StartArguments(["SHR", "--combat"]).opponents == nil)
    }

    @Test func practice() {
        #expect(!StartArguments(["SHR", "--cafe"]).isCombat)
        #expect(StartArguments(["SHR", "--combat"]).isCombat && StartArguments(["SHR", "--boiler-room"]).isCombat)
        #expect(StartArguments(["SHR", "--roof"]).isCombat && StartArguments(["SHR", "--carousel"]).isCombat)
        #expect(StartArguments(["SHR", "--incubator"]).isCombat && StartArguments(["SHR", "--incubus"]).isCombat)
        #expect(StartArguments(["SHR", "--mall"]).isCombat && !StartArguments(["SHR", "--map", "4_03"]).isCombat)
    }
}
