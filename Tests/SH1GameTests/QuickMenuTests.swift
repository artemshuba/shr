import Testing
@testable import SH1Game

struct QuickMenuTests {
    private static let sections = [
        QuickMenu.Section(
            "Graphics",
            [
                .init("fog", "Fog", .choice(["Original", "Layered", "Off"], selected: 0)),
                .toggle("shadows", "Shadows", isOn: true, isEnabled: false),
            ]),
        QuickMenu.Section("Mods", [.toggle("blood", "Blood", isOn: false), .toggle("snow", "Snow", isOn: true)]),
        QuickMenu.Section(
            "Locations",
            [
                .init("0-1", "0-1 Café 5to2", .action), .init("1-2", "1-2 Other School", .action),
                .init("2-0", "2-0 Old Silent Hill", .action), .init("1-0", "1-0 School", .action, isEnabled: false),
            ]),
    ]

    private static func titles(_ menu: QuickMenu) -> [String] { menu.rows.compactMap { $0.entry?.title } }
    private static func selection(_ menu: QuickMenu) -> String? { menu.selected.flatMap { menu.rows[$0].entry?.id } }

    private static func menu(_ query: String = "", recent: [String] = []) -> QuickMenu {
        var menu = QuickMenu(sections, recent: recent)
        for character in query { menu.type(character) }
        return menu
    }

    @Test(arguments: [
        ("blo", "blood"), ("2_0", "2-0"), ("2-0", "2-0"), ("20", "2-0"), ("cafe", "0-1"), ("school", "1-2"),
        ("other sch", "1-2"), ("sch oth", "1-2"), ("layered", "fog"), ("hill", "2-0"), ("chool", "1-2"),
    ])
    func searchFinds(query: String, id: String) {
        #expect(Self.selection(Self.menu(query)) == id)
    }

    /// A title that begins with the word comes before one that has it later, and a value comes last.
    @Test func bestMatchComesFirst() {
        let sections = [
            QuickMenu.Section(
                "One",
                [
                    .init("value", "Look", .choice(["Red", "Blue"], selected: 0)), .init("inside", "Covered", .action),
                    .init("word", "Dark Red", .action), .init("start", "Red Sky", .action),
                ])
        ]
        var menu = QuickMenu(sections)
        for character in "red" { menu.type(character) }
        #expect(menu.rows.compactMap { $0.entry?.id } == ["start", "word", "inside", "value"])
    }

    @Test func searchCanFindNothingAndBeTakenBack() {
        var menu = Self.menu("blox")
        #expect(menu.rows.isEmpty && menu.selected == nil && menu.choose() == nil)
        menu.move(by: 1)
        menu.jump(by: 1)
        #expect(menu.selected == nil)
        menu.erase()
        #expect(Self.titles(menu) == ["Blood"])
        for _ in 0..<5 { menu.erase() }
        #expect(menu.query.isEmpty && Self.selection(menu) == "fog" && menu.rows.first == .heading("Graphics"))
        menu.type(" ")
        #expect(menu.query.isEmpty)
    }

    @Test func lineStopsOnlyWhereSomethingIsOpen() {
        var menu = Self.menu(), way = [Self.selection(menu)]
        for _ in 0..<6 {
            menu.move(by: 1)
            way.append(Self.selection(menu))
        }
        #expect(way == ["fog", "blood", "snow", "0-1", "1-2", "2-0", "fog"])
        menu.move(by: -1)
        #expect(Self.selection(menu) == "2-0")

        menu.jump(by: 1)
        #expect(Self.selection(menu) == "fog")
        menu.jump(by: 1)
        #expect(Self.selection(menu) == "blood")
        menu.jump(by: -1)
        menu.jump(by: -1)
        #expect(Self.selection(menu) == "0-1")
    }

    @Test func choosingTurnsAValueOrPerforms() {
        let fog = Self.menu("fog")
        #expect(fog.choose() == .choose("fog", 1) && fog.choose(by: 1) == .choose("fog", 1))
        #expect(fog.choose(by: -1) == .choose("fog", 2))
        let place = Self.menu("20")
        #expect(place.choose() == .perform("2-0") && place.choose(by: 1) == nil)
    }

    /// A gray entry with a note can say why it is gray, but not change.
    @Test func grayEntryWithANoteOnlyExplains() {
        let sky = SettingsPage.Entry.toggle("sky", "Sky", isOn: false, isEnabled: false, note: "Needs light.")
        let menu = QuickMenu([QuickMenu.Section("Mods", [sky])])
        #expect(menu.selectedEntry == sky && menu.hasNotes && !Self.menu().hasNotes)
        #expect(menu.choose() == nil && menu.choose(by: 1) == nil)
    }

    /// What is closed now or no longer there does not count.
    @Test func lastUsedComesFirst() {
        var menu = Self.menu(recent: ["snow", "gone", "1-0", "2-0"])
        #expect(menu.rows.prefix(4).map { $0.entry?.id } == [nil, "snow", "2-0", nil])
        #expect(menu.rows.first == .heading(QuickMenu.recentTitle) && Self.selection(menu) == "snow")

        // The line stays where it is, among the recent ones or in the section.
        var sections = Self.sections
        sections[1] = QuickMenu.Section("Mods", [.toggle("snow", "Snow", isOn: false)])
        menu.update(sections)
        #expect(menu.selected == 1 && menu.rows[1].entry?.kind == .choice(["Off", "On"], selected: 0))
        for _ in 0..<3 { menu.move(by: 1) }
        let place = menu.selected
        menu.update(Self.sections)
        #expect(Self.selection(menu) == "snow" && menu.selected == place.map { $0 + 1 })
    }

    /// The menu changes the options also while their own screen is open, which must not write the old ones back.
    @Test func openScreenTakesTheOptions() {
        var screen = OptionsScreen(GameOptions(), pages: [], from: .game), options = GameOptions()
        options.brightness = 6
        screen.update(options)
        screen.tick(MenuPad(), screen: .clear)
        #expect(screen.options.brightness == 6)
    }
}
