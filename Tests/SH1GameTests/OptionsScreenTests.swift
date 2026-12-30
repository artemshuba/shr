import Foundation
import SH1Assets
import Testing
@testable import SH1Game

/// The options without a picture.
private struct Panel {
    /// Longer than the line and any fade need.
    private static let settling = 40

    var screen: OptionsScreen
    private(set) var sounds = [StorySounds.Cue]()
    private(set) var requests = [SettingsRequest]()
    private(set) var isOver = false
    private var fade = BlackScreen.black
    private var pad = MenuPad()

    init(
        _ options: GameOptions = GameOptions(), pages: [SettingsPage] = [],
        from origin: OptionsScreen.Origin = .inventory
    ) {
        screen = OptionsScreen(options, pages: pages, from: origin)
        run()
    }

    mutating func run(_ held: Set<MenuButton> = [], pressed: Set<PadButton> = [], _ pictures: Int = settling) {
        for picture in 0..<pictures where !isOver {
            pad.update(held, pressed: picture == 0 ? pressed : [])
            screen.tick(pad, screen: fade)
            if let request = screen.request { requests.append(request) }
            for effect in screen.effects {
                switch effect {
                case .call(let cue), .sound(let cue, _): sounds.append(cue)
                case .fade(let direction): fade.start(direction)
                case .leave: isOver = true
                case .setFlag: break
                }
            }
            fade.advance(raw: 82)
        }
    }

    mutating func press(_ buttons: MenuButton...) {
        for button in buttons {
            run([button], 1)
            run()
        }
    }

    /// Presses a button of the pad that means nothing to the menus.
    mutating func press(pad button: PadButton) {
        run(pressed: [button], 1)
        run()
    }
}

struct OptionsScreenTests {
    private static let pages = [
        SettingsPage(
            "first", title: "First",
            entries: [
                .init("words", "Words", .choice(["a", "b", "c"], selected: 2)),
                .toggle("gray", "Gray", isOn: false, isEnabled: false), .init("act", "Act", .action),
                .init("more", "More", .link("hidden")),
            ]),
        SettingsPage("hidden", title: "Hidden", isListed: false, entries: [.toggle("deep", "Deep", isOn: false)]),
    ]

    @Test func valuesTurnBothWays() {
        var panel = Panel()
        panel.press(.down, .down, .down, .down, .right)
        #expect(panel.screen.cursor.selected == OptionEntry.vibration.rawValue && !panel.screen.options.vibrates)
        panel.press(.left, .down, .left, .down, .right)
        let options = panel.screen.options
        #expect(options.vibrates && options.loadsAtOnce && options.isMono)
        #expect(panel.sounds.allSatisfy { $0 == .choice })
    }

    /// A button that is held moves the bar on, and the end of the bar answers a press.
    @Test func volumesMoveByNotches() {
        var panel = Panel()
        for _ in 0..<OptionEntry.effectsVolume.rawValue { panel.press(.down) }
        panel.press(.left, .left)
        #expect(panel.screen.options.effectsVolume == 112 && panel.screen.options.musicVolume == 128)
        // The original gives the music the volume of the effects, until the line stands on the music again.
        #expect(SoundLevels(panel.screen.options).music == 112)
        panel.press(.up)
        #expect(SoundLevels(panel.screen.options).music == 128)
        panel.press(.down)
        panel.run([.left], 120)
        #expect(panel.screen.options.effectsVolume == 0)
        panel.run()
        panel.press(.left)
        #expect(panel.sounds.last == .error)
    }

    @Test func languageBelongsToTheMainMenu() {
        var panel = Panel()
        panel.press(.up)
        #expect(panel.screen.cursor.selected == OptionEntry.effectsVolume.rawValue)
        var title = Panel(from: .title)
        title.press(.up)
        #expect(title.screen.cursor.selected == OptionEntry.language.rawValue)

        // Also with the pages of SHR below it.
        title = Panel(pages: Self.pages, from: .title)
        title.press(.up, .up)
        #expect(title.screen.cursor.selected == OptionEntry.language.rawValue)
    }

    @Test func shouldersTurnThePage() {
        var panel = Panel()
        panel.press(.down, .leftShoulder)
        #expect(panel.screen.page == .extra && panel.screen.count == 6)
        panel.press(.right, .down, .left, .up, .up, .right)
        let options = panel.screen.options
        #expect(!options.holdsToAim && options.bloodColor == .black && options.aimsForPlayer)
        panel.press(.rightTrigger)
        #expect(panel.screen.page == .main && panel.screen.cursor.selected == 0)
    }

    /// `extraOptionsEnabled`
    @Test func rewardsAddTwoEntries() {
        var options = GameOptions()
        options.rewards = 0b11
        var panel = Panel(options)
        panel.press(.leftShoulder, .up)
        #expect(panel.screen.cursor.selected == ExtraOptionEntry.bulletFactor.rawValue)
        panel.press(.left)
        #expect(panel.screen.options.bulletFactor == 2)
        panel.press(.right, .up, .right)
        #expect(panel.screen.options.bulletFactor == 0 && panel.screen.options.usesSelfView)
    }

    @Test func brightnessKeepsItsLimits() {
        var panel = Panel()
        panel.press(.down, .enter)
        #expect(panel.screen.page == .brightness)
        for _ in 0..<9 { panel.press(.right) }
        #expect(panel.screen.options.brightness == 7)
        panel.press(.cancel)
        #expect(panel.screen.page == .main && panel.screen.cursor.selected == OptionEntry.brightness.rawValue)
    }

    @Test func pictureMovesByPixels() {
        var panel = Panel()
        panel.press(.down, .down, .down, .enter, .right, .right, .up)
        #expect(panel.screen.options.screenX == 2 && panel.screen.options.screenY == -1)
        panel.press(.cancel)
        #expect(panel.screen.page == .main && !panel.isOver)
    }

    /// Options_ControllerMenu_Control
    @Test func buttonsAreGivenOut() {
        var panel = Panel()
        panel.press(.down, .down, .enter)
        // TYPE 2, and back to the first.
        panel.press(.down, .down, .enter)
        #expect(panel.screen.options.bindings == PadBindings.presets[1])
        panel.press(.up, .enter)
        #expect(panel.screen.options.bindings == PadBindings.presets[0])

        // L3 becomes the last action, "Option".
        panel.press(.right)
        panel.press(.up)
        panel.press(pad: .leftStick)
        #expect(panel.screen.options.bindings[.option] == [.leftStick])
        #expect(panel.screen.options.bindings.actions(of: .leftStick) == [.option])
    }

    /// Cross can leave neither the menus nor the game without its action.
    @Test func neededButtonsStay() {
        var bindings = PadBindings.presets[0]
        #expect(bindings.toggle(.cross, for: .action) == .refused(by: .action))
        #expect(bindings.toggle(.cross, for: .cancel) == .accepted)
        #expect(bindings[.enter] == [.start] && bindings[.cancel].contains(.cross))
        #expect(bindings.toggle(.start, for: .cancel) == .refused(by: .enter))
    }

    /// A gray entry with a note can say why it is gray, but not change.
    @Test func grayEntryWithANoteOnlyExplains() {
        let page = SettingsPage(
            "mods", title: "Mods",
            entries: [
                .toggle("wind", "Wind", isOn: false), .toggle("old", "Old", isOn: false, isEnabled: false),
                .toggle("sky", "Sky", isOn: false, isEnabled: false, note: "Needs light."),
            ])
        var panel = Panel(pages: [page])
        panel.press(.up, .enter, .down)
        #expect(panel.screen.page == .settings(0) && panel.screen.cursor.selected == 2)
        panel.press(.right, .left, .enter)
        #expect(panel.requests.isEmpty)
    }

    @Test func pagesOfTheHostFollowTheOriginalOnes() {
        var panel = Panel(pages: Self.pages)
        panel.press(.up, .enter)
        #expect(panel.screen.page == .settings(0))
        panel.press(.right)
        #expect(panel.requests == [.choose("words", 0)])

        // Past the gray one.
        panel.press(.down, .enter, .down, .enter)
        #expect(panel.requests.last == .perform("act") && panel.screen.page == .settings(1))
        panel.press(.enter, .cancel)
        #expect(panel.requests.last == .choose("deep", 1) && panel.screen.page == .settings(0))
        #expect(panel.screen.cursor.selected == 3)
        panel.press(.cancel)
        #expect(panel.screen.page == .main && panel.screen.cursor.selected == 10)
        panel.press(.cancel, .cancel)
        #expect(panel.isOver)
    }

    @Test func optionButtonClosesWhatItHasOpened() {
        var inventory = Panel(), game = Panel(from: .game)
        inventory.press(.options)
        game.press(.options)
        #expect(!inventory.isOver && game.isOver && game.sounds == [.declines])
    }

    @Test func optionsAreKeptAsText() throws {
        var options = GameOptions()
        options.bindings = PadBindings.presets[2]
        options.language = .spanish
        options.bloodColor = .violet
        let data = try JSONEncoder().encode(options)
        #expect(try JSONDecoder().decode(GameOptions.self, from: data) == options)
    }
}
