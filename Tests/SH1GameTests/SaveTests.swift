import Foundation
import SH1Assets
import Testing
@testable import SH1Game

private func story(count: Int = 0) -> StorySave {
    var belongings = Belongings()
    belongings.take(.healthDrink, count: 3)
    belongings.take(.houseKey)
    belongings.take(.radio)
    belongings.takePaperMap(1)
    var condition = StoryCondition()
    condition.health = 70 * 4096
    condition.weapons = [.handgun, .pipe]
    condition.weaponInHand = .pipe
    condition.ammunition.keep([.handgun: 4, .handgunBullets: 45])

    var save = StorySave(
        flags: [5, 2, 186], position: [3, -260], yaw: 1, belongings: belongings, condition: condition)
    save.saveCount = count
    save.playTime = 3725
    return save
}

private func record(count: Int = 0, at place: Int = 1) -> SaveRecord {
    SaveRecord(story(count: count), in: Location.cafe.name, at: place)
}

/// The list of saves without a world around it.
private struct OpenList {
    /// Longer than the card takes.
    private static let settling = 80

    var screen: SaveScreen
    private(set) var outcomes = [SaveScreen.Outcome]()
    private(set) var messages = [SaveScreen.Message]()
    private var pad = MenuPad()

    init(_ mode: SaveScreen.Mode, card: SaveCard) {
        screen = SaveScreen(mode, card: card)
        settle()
    }

    mutating func press(_ buttons: MenuButton...) {
        for button in buttons {
            tick([button])
            settle()
        }
    }

    mutating func tick(_ buttons: Set<MenuButton> = [], on blackScreen: BlackScreen = .clear) {
        pad.update(buttons)
        screen.tick(pad, screen: blackScreen)
        if let outcome = screen.outcome { outcomes.append(outcome) }
        if let message = screen.message, messages.last != message { messages.append(message) }
    }

    private mutating func settle() {
        for _ in 0..<Self.settling { tick() }
    }
}

@Test func savesKeepEverything() throws {
    let saved = record(count: 7)
    let data = try JSONEncoder().encode(saved), read = try JSONDecoder().decode(SaveRecord.self, from: data)
    #expect(read == saved && read.location == .cafe && read.count == 7)

    let story = read.story
    #expect(SaveRecord(story, in: Location.cafe.name, at: 1) == saved)
    #expect(story.flags == [2, 5, 186] && story.belongings.healthDrinks == 3 && story.belongings.isRadioOn)
    #expect(story.condition.weapons == [.handgun, .pipe] && story.condition.weaponInHand == .pipe)
    #expect(story.condition.ammunition[.handgun].loaded == 4 && story.condition.ammunition[.handgun].reserve == 45)
}

@Test func savesKeepTheDifficulty() throws {
    var hard = story()
    hard.playthrough.difficulty = .hard
    let data = try JSONEncoder().encode(SaveRecord(hard, in: Location.cafe.name, at: 1))
    #expect(try JSONDecoder().decode(SaveRecord.self, from: data).story.playthrough.difficulty == .hard)

    // A save from before the game counted anything.
    var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(fields.removeValue(forKey: "playthrough") != nil)
    let old = try JSONDecoder().decode(SaveRecord.self, from: JSONSerialization.data(withJSONObject: fields))
    #expect(old.story.playthrough.difficulty == .normal)
}

/// MEMCARD_FILE_COUNT_MAX and MEMCARD_SAVES_COUNT_MAX
@Test func cardFillsFileByFile() throws {
    var card = SaveCard()
    #expect(card.nextInFile == nil && card.nextFile == .init(file: 0, index: 0))
    for number in 0..<15 * 11 {
        let place = try #require(card.nextInFile ?? card.nextFile)
        #expect(place == .init(file: number / 11, index: number % 11))
        card.write(record(), to: place)
    }
    #expect(card.nextInFile == nil && card.nextFile == nil && card.newest == .init(file: 14, index: 10))

    card.write(record(count: 1), to: .init(file: 3, index: 2))
    #expect(card.newest == .init(file: 3, index: 2) && card.entries.count == 165)
}

@Test func newSaveGoesToAFreePlace() throws {
    var list = OpenList(.save(record()), card: SaveCard())
    #expect(list.screen.rows == [.newFile(at: .init(file: 0, index: 0))] && list.screen.details == nil)

    list.press(.enter)
    #expect(list.messages == [.isSaving, .finishedSaving])
    guard case .write(let card, let saved) = try #require(list.outcomes.first) else { return }
    #expect(saved == record(count: 1) && card.entries.map(\.record) == [saved])
    #expect(list.screen.rows == [.save(saved, at: .init(file: 0, index: 0)), .newSave(at: .init(file: 0, index: 1))])

    // The same visit counts on.
    list.press(.down, .enter)
    #expect(list.outcomes.count == 2 && list.screen.rows.count == 3)
    #expect(list.screen.details?.count == 2)
}

@Test func oldSaveIsLostOnlyAfterAQuestion() {
    var card = SaveCard()
    card.write(record(count: 3), to: .init(file: 0, index: 0))
    var list = OpenList(.save(record(count: 8)), card: card)
    list.press(.up, .enter)
    #expect(list.screen.overwrites == false && !list.screen.showsDetails)

    list.press(.enter)
    #expect(list.screen.overwrites == nil && list.outcomes.isEmpty)
    list.press(.enter, .left)
    #expect(list.screen.overwrites == true)
    list.press(.enter)
    #expect(list.outcomes.count == 1 && list.screen.details == record(count: 9))

    list.press(.cancel)
    #expect(list.screen.isFadingOut && list.screen.effects.isEmpty)
    list.tick(on: .black)
    #expect(list.screen.effects == [.leave])
}

@Test func newestSaveIsLoadedFirst() {
    var list = OpenList(.load, card: SaveCard())
    #expect(list.screen.rows == [.noData])
    list.press(.enter)
    #expect(list.outcomes.isEmpty && list.messages.isEmpty)

    var card = SaveCard()
    for count in 0..<3 { card.write(record(count: count), to: .init(file: 0, index: 2 - count)) }
    list = OpenList(.load, card: card)
    #expect(list.screen.selected == 0 && list.screen.details == record(count: 2))

    list.press(.down, .enter)
    #expect(list.outcomes.isEmpty)
    list.tick(on: .black)
    #expect(list.outcomes == [.load(record(count: 1))])
}
