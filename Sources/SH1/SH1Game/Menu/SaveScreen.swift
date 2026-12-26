import SH1Assets

/// The list of saves: GameState_LoadSavegameScreen_Update, which saves as well. One tick is one picture of the PAL
/// original.
///
/// The card of the player is in the first slot. Nothing is in the second one.
package struct SaveScreen: Sendable {
    /// `g_SaveScreen_SaveScreenState`
    enum Mode: Sendable, Equatable {
        case save(SaveRecord)
        case load
    }

    /// `e_SavegameEntryType`, as far as a card that always works has them.
    package enum Row: Sendable, Equatable {
        case save(SaveRecord, at: SaveCard.Place)
        case newSave(at: SaveCard.Place)
        case newFile(at: SaveCard.Place)
        /// A card without any saves, when one has to be loaded.
        case noData

        package var place: SaveCard.Place? {
            switch self {
            case .save(_, let place), .newSave(let place), .newFile(let place): place
            case .noData: nil
            }
        }
    }

    /// SaveScreen_MemCardStateDraw
    package enum Message: Sendable { case isSaving, finishedSaving, isLoading, finishedLoading }

    /// What the last tick asked for besides ``effects``.
    enum Outcome: Sendable, Equatable {
        case write(SaveCard, SaveRecord)
        case load(SaveRecord)
    }

    private enum Step: Sendable, Equatable {
        case start
        case browse
        /// The question before an old save is lost, with the answer that is chosen.
        case ask(overwrites: Bool)
        case write(pictures: Int)
        case read(pictures: Int)
        case leave
        case finish(SaveRecord)
    }

    /// The rows that fit on the screen.
    package static let visibleRows = 5
    /// Custom. How long a card takes that has to do nothing, in pictures.
    private static let cardTime = 25
    /// Pictures that a message stays after the last one that set it.
    private static let messageTime = 30, loadedMessageTime = 300
    /// SAVE_FLASH_TIMER_MAX
    package static let flashLength = 40

    let mode: Mode
    private var card: SaveCard
    package private(set) var rows = [Row]()
    /// `g_SlotElementSelectedIdx`
    package private(set) var selected = 0
    /// `g_SaveScreen_HiddenSaves`: how many rows have moved out at the top.
    package private(set) var hidden = 0
    /// Nil while the screen has none.
    package private(set) var message: Message?
    /// `g_SaveScreen_LastSaveIdx`
    package private(set) var savedRow: Int?
    /// `g_SaveScreen_SaveFlashTimer`
    package private(set) var flash = flashLength
    /// Pictures since the screen has opened, for all that blinks.
    package private(set) var frame = 0
    private(set) var effects = [MenuEffect]()
    private(set) var outcome: Outcome?
    private var step = Step.start
    private var messageTimer = 0
    /// How often the player has saved on this screen.
    private var savesDone = 0
    /// Whether the first picture still has to find the rows around the selected one.
    private var isFirstPicture = true
    private let loadsAtOnce: Bool

    /// - Parameter loadsAtOnce: Whether the newest save goes on without a question: GameState_AutoLoadSavegame_Update.
    init(_ mode: Mode, card: SaveCard, loadsAtOnce: Bool = false) {
        self.mode = mode
        self.card = card
        self.loadsAtOnce = loadsAtOnce && card.newest != nil
        rows = Self.rows(of: card, mode: mode)
        // The place for a new save, and the newest save when there is one to load.
        selected =
            switch mode {
            case .save: rows.firstIndex { if case .save = $0 { false } else { true } } ?? newestRow ?? 0
            case .load: newestRow ?? 0
            }
    }

    private var newestRow: Int? { rows.firstIndex { $0.place != nil && $0.place == card.newest } }

    /// Whether the question stands on the screen, and the answer that is chosen.
    package var overwrites: Bool? {
        if case .ask(let overwrites) = step { overwrites } else { nil }
    }
    /// Whether the screen tells about the selected save.
    package var showsDetails: Bool { overwrites == nil && message == nil }
    package var isFadingOut: Bool { step == .leave }
    /// Whether the card is in use, which nothing may interrupt.
    package var isBusy: Bool {
        switch step {
        case .write, .read, .finish: true
        case .start, .browse, .ask, .leave: false
        }
    }

    /// MemCard_ElementsUpdate
    private static func rows(of card: SaveCard, mode: Mode) -> [Row] {
        var rows = card.entries.map { Row.save($0.record, at: $0.place) }
        guard mode != .load else { return rows.isEmpty ? [.noData] : rows }

        if let place = card.nextInFile {
            // Behind the saves of its file.
            let index = card.entries.lastIndex { $0.place.file == place.file && $0.place.index < place.index }
            rows.insert(.newSave(at: place), at: index.map { $0 + 1 } ?? 0)
        } else if let place = card.nextFile {
            rows.append(.newFile(at: place))
        }
        return rows
    }

    mutating func tick(_ pad: MenuPad, screen: BlackScreen) {
        effects = []
        outcome = nil
        frame += 1
        let last = message
        message = nil
        switch step {
        case .start:
            effects.append(.fade(.reveals))
            step = loadsAtOnce ? .read(pictures: 0) : .browse
        case .browse: browse(pad)
        case .ask(let overwrites): answer(pad, overwrites: overwrites)
        case .write(let pictures): write(after: pictures)
        case .read(let pictures): read(after: pictures)
        case .leave: if screen.isBlack { effects.append(.leave) }
        case .finish(let record): if screen.isBlack { outcome = .load(record) }
        }

        if messageTimer > 0 {
            messageTimer -= 1
            message = currentMessage
            if message == .finishedSaving && last != message {
                savedRow = selected
                flash = 0
            }
        }
        frameRows()
        flash = min(flash + 1, Self.flashLength)
    }

    private var currentMessage: Message {
        switch (mode, step) {
        case (.save, .write): .isSaving
        case (.save, _): .finishedSaving
        case (.load, .read): .isLoading
        case (.load, _): .finishedLoading
        }
    }

    // MARK: - Steps

    private mutating func browse(_ pad: MenuPad) {
        if rows[selected] != .noData {
            if pad.pulsed.contains(.up) && selected > 0 { move(by: -1) }
            if pad.pulsed.contains(.down) && selected < rows.count - 1 { move(by: 1) }
        }
        if pad.hasClicked(.enter) && rows[selected] != .noData {
            effects.append(.call(.accepts))
            switch (mode, rows[selected]) {
            case (.save, .save): step = .ask(overwrites: false)
            case (.save, _): step = .write(pictures: 0)
            case (.load, _): step = .read(pictures: 0)
            }
        } else if pad.hasClicked(.cancel) {
            effects += [.fade(.covers), .call(.declines)]
            step = .leave
        }
    }

    private mutating func move(by rows: Int) {
        selected += rows
        effects.append(.call(.choice))
    }

    private mutating func answer(_ pad: MenuPad, overwrites: Bool) {
        messageTimer = 0
        var overwrites = overwrites
        if pad.hasClicked(.left) {
            overwrites = true
            effects.append(.call(.choice))
        }
        if pad.hasClicked(.right) {
            overwrites = false
            effects.append(.call(.choice))
        }
        step = .ask(overwrites: overwrites)
        if pad.hasClicked(.enter) {
            step = overwrites ? .write(pictures: 0) : .browse
            effects.append(.call(.accepts))
        } else if pad.hasClicked(.cancel) {
            step = .browse
            effects.append(.call(.declines))
        }
    }

    private mutating func write(after pictures: Int) {
        guard pictures == Self.cardTime else {
            messageTimer = Self.messageTime
            step = .write(pictures: pictures + 1)
            return
        }
        guard case .save(var record) = mode, let place = rows[selected].place else { return }

        record.count = record.isNextGame ? 0 : record.count + savesDone + 1
        savesDone += 1
        card.write(record, to: place)
        rows = Self.rows(of: card, mode: mode)
        selected = rows.firstIndex { $0.place == place } ?? 0
        outcome = .write(card, record)
        step = .browse
    }

    private mutating func read(after pictures: Int) {
        guard pictures == Self.cardTime else {
            messageTimer = Self.messageTime
            step = .read(pictures: pictures + 1)
            return
        }
        guard case .save(let record, _) = rows[selected] else { return }

        messageTimer = Self.loadedMessageTime
        effects.append(.fade(.covers))
        step = .finish(record)
    }

    // MARK: - Rows

    /// SaveScreen_SavesSlotDraw: the selected row stays in the middle of the five as long as there are more.
    private mutating func frameRows() {
        if isFirstPicture {
            hidden = selected == rows.count - 2 ? selected - 3 : selected - 2
            isFirstPicture = false
        }
        if rows.count <= Self.visibleRows || selected == 0 {
            hidden = 0
        } else if selected > rows.count - 2 {
            hidden = rows.count - Self.visibleRows
        } else {
            hidden = max(hidden, selected - 3)
            hidden = min(hidden, selected - 1)
        }
    }
}

// MARK: - For the picture

extension SaveScreen {
    /// SaveScreen_ElementInfoDraw. Nil for a place without a save.
    package var details: SaveRecord? {
        guard showsDetails, case .save(let record, _) = rows[selected] else { return nil }

        return record
    }
}
