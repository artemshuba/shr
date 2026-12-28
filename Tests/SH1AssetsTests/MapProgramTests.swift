import SH1TestSupport
import Testing
@testable import SH1Assets

/// The scenes of the old town, run from the disc without a game around them. `MapVisitTests` plays those of all maps.
@Suite(.needsDisc)
struct MapProgramTests {
    /// What a scene is expected to do for a player who agrees to everything.
    struct Sample: Sendable, CustomTestStringConvertible {
        let row: Int
        /// Event flags that it sets, besides those that the map always sets.
        let flags: Set<Int>
        /// The number of its first page.
        var page: Int?
        /// The things that Harry gets, by their numbers.
        var items: [Int] = []
        /// A sound command, such as a voice.
        var command: Int?

        var testDescription: String { "row \(row)" }
    }

    /// Answers a scene the way a hasty player would.
    private struct Player {
        /// Q12 seconds of a picture at 25 a second.
        private static let picture = 164
        /// A page shows, turns, shows again and ends.
        private static let answers = [-1, 0, 0, 1]

        private(set) var requests = [ProgramRequest]()
        private var asked = 0
        var state: ProgramState

        init(flags: Set<Int>) {
            state = ProgramState(
                MapSituation(flags: flags, items: [:], position: .zero),
                enemies: Array(repeating: .max, count: MapName.all.count), elapsed: Self.picture)
        }

        mutating func answer(_ request: ProgramRequest) -> Int {
            requests.append(request)
            switch request {
            case .message:
                defer { asked += 1 }
                return Self.answers[asked % Self.answers.count]
            case .closeUp, .use: return 1
            default: return 0
            }
        }

        /// Fades and bars take no time here, and the button goes up and down.
        mutating func finishPicture(_ last: ProgramState) {
            state = last
            state.worldTime = Self.picture
            state.fade = state.fade == .covers ? .black : state.fade == .reveals ? .clear : state.fade
            state.bars = state.bars == .appear ? .shown : state.bars == .leave ? .hidden : state.bars
            state.keys = state.keys.isEmpty ? [.accept] : []
        }
    }

    /// Two minutes of pictures, more than any scene of the town needs.
    private static let patience = 3000
    /// The functions of the town set it as they start.
    private static let startFlag = 172

    @Test(arguments: [
        Sample(row: 41, flags: [147, 875, 930], page: 19, items: [83], command: 4173),
        Sample(row: 42, flags: [], page: 22),
        Sample(row: 43, flags: [161], page: 16, items: [129]),
        Sample(row: 47, flags: [870, 872, 874], page: 17),
        Sample(row: 52, flags: [148], page: 24, items: [84]),
        Sample(row: 57, flags: [148, 149], page: 28, items: [65]),
        Sample(row: 60, flags: [151], page: 30, items: [67]),
    ])
    func townSceneTellsItsStory(_ sample: Sample) throws {
        let story = try #require(try TestDisc.map(.town).story)
        let event = try #require(story.events.first { $0.row == sample.row }), slot = try #require(event.slot)
        var player = Player(flags: event.requiredFlag == 0 ? [] : [event.requiredFlag])
        var program = story.program(), state = player.state
        program.enter(&state, isNewMap: true) { _ in 0 }
        program.begin(row: event.row, usedItem: nil)

        var pictures = 0, hasEnded = false
        while pictures < Self.patience, !hasEnded {
            program.updateWorld(&state) { _ in 0 }
            hasEnded = program.runScene(slot: slot, &state) { player.answer($0) }
            player.finishPicture(state)
            state = player.state
            pictures += 1
        }

        #expect(hasEnded)
        #expect(state.situation.flags.subtracting([Self.startFlag]) == sample.flags)
        #expect(player.requests.lazy.compactMap(\.page).first == sample.page)
        #expect(player.requests.compactMap(\.item) == sample.items)
        if let command = sample.command { #expect(player.requests.contains(.call(command))) }
    }

    /// The one number that answers a function keeps all that it asks about the floor.
    @Test func floorGoesThroughOneNumber() {
        for height in [-32_768, -1, 0, 5000] {
            for slope in [SIMD2(0, 0), [-1400, 2], [3000, -4096]] {
                let floor = ProgramFloor(height: height, kind: 11, slope: slope)
                #expect(ProgramFloor(answer: floor.answer) == floor)
            }
        }
    }

    /// SHR has the dust and the marks of the larva itself, so the machine may not run into their functions.
    @Test func mallLeavesTheFloorAlone() throws {
        let story = try #require(try TestDisc.map(.mall).story)
        #expect(story.missingCalls.isEmpty, "\(story.missingCalls)")
        #expect(story.televisionSheets != nil)
        #expect(try #require(try TestDisc.map(.town).story).televisionSheets == nil)
    }

    /// Every scene of the town has all that it needs.
    @Test func townHasNoGaps() throws {
        let story = try #require(try TestDisc.map(.town).story)
        #expect(story.missingCalls.isEmpty && story.sceneRows.count > 20)
    }
}

extension ProgramRequest {
    fileprivate var page: Int? { if case .message(let page, _, _) = self { page } else { nil } }
    fileprivate var item: Int? { if case .give(let item, _) = self { item } else { nil } }
}
