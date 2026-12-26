import Foundation

/// A PAL attract recording pairs an initial save (DEMO) with controller samples (PLAY).
/// Only the initial save contains the player's position and inventory.
package struct DemoRecording: Sendable {
    /// Positive button masks after conversion from the active-low PS1 pad packet.
    package struct Buttons: OptionSet, Sendable {
        package let rawValue: UInt16

        package init(rawValue: UInt16) { self.rawValue = rawValue }

        package static let up = Self(rawValue: 1 << 4)
        package static let right = Self(rawValue: 1 << 5)
        package static let down = Self(rawValue: 1 << 6)
        package static let left = Self(rawValue: 1 << 7)
        package static let leftShoulder = Self(rawValue: 1 << 10)
        package static let rightShoulder = Self(rawValue: 1 << 11)
    }

    package struct Bindings: Sendable {
        package let enter, cancel, action, aim, light, run, view, stepLeft, stepRight, inventory, map: Buttons
        package let holdAim, reverseRun: Bool
        /// Whether Harry only turns his arms to an enemy, and not himself. The options call the opposite Auto Aiming.
        package let extraAutoAiming: Bool

        // s_ControllerConfig starts at byte zero of s_OptionsConfig.
        fileprivate init(_ config: Data) {
            func mask(at offset: Int) -> Buttons {
                Buttons(rawValue: UInt16(config.u16(offset)))
            }
            enter = mask(at: 0x00)
            cancel = mask(at: 0x02)
            action = mask(at: 0x06)
            aim = mask(at: 0x08)
            light = mask(at: 0x0a)
            run = mask(at: 0x0c)
            view = mask(at: 0x0e)
            stepLeft = mask(at: 0x10)
            stepRight = mask(at: 0x12)
            inventory = mask(at: 0x16)
            map = mask(at: 0x18)
            holdAim = config.u8(0x23) != 0
            reverseRun = config.u8(0x2b) != 0
            extraAutoAiming = config.u8(0x2c) != 0
        }
    }

    /// Preserve inventory items outside the set used by the combat tests.
    package struct Item: Hashable, Sendable {
        package let id: Int
        package static let knife = Item(id: 128)
        package static let pipe = Item(id: 129)
        package static let handgun = Item(id: 160)
        package static let handgunAmmo = Item(id: 192)
    }

    package enum Screen: Int, Sendable {
        case game = 11
        case paperMap = 15
    }

    /// s_DemoPlaybackFrame, sys/demo.h. Screen IDs refer to the state before input.
    package struct Frame: Sendable {
        fileprivate static let size = 16
        package let buttons: Buttons
        package let leftStick, rightStick: SIMD2<UInt8>
        package let expected: Screen
        package let interval: Int
        package let seed: UInt32

        fileprivate init(_ playback: Data, index: Int, demo: Int) throws {
            let base = index * Self.size
            buttons = Buttons(rawValue: ~UInt16(playback.u16(base + 2)))
            rightStick = SIMD2(playback[base + 4], playback[base + 5])
            leftStick = SIMD2(playback[base + 6], playback[base + 7])
            interval = playback.u8(base + 9)
            guard (1...4).contains(interval), let screen = Screen(rawValue: playback.i8(base + 8)) else {
                throw FormatError("Invalid demo \(demo) at PLAY record \(index + 1).")
            }
            expected = screen
            seed = UInt32(playback.u32(base + 12))
        }
    }

    /// What the save says about the story: `s_Savegame`.
    package struct Story: Sendable {
        private static let toggles = 0xac, enemies = 0xb0, paperMaps = 0x164, flags = 0x168, settings = 0x260
        private static let enemyWords = 45, flagWords = 52, wordBits = 32
        /// Where the bits of `gameDifficulty` begin.
        private static let difficultyShift = 28

        /// The event flags that are set.
        package let flags: Set<Int>
        /// `mapEnemyStates`: one bit for each enemy that has not died for good, by the number of its map.
        package let livingEnemies: [UInt32]
        /// By `e_PaperMapIdx`.
        package let paperMaps: Set<Int>
        package let paperMap: Int
        package let isRadioOn, isFlashlightOn: Bool
        /// `e_GameDifficulty`: -1, 0 or 1.
        package let difficulty: Int

        fileprivate init(_ state: Data) {
            func word(_ offset: Int) -> UInt32 { UInt32(state.u32(Layout.save + offset)) }
            func bits(of word: UInt32) -> [Int] { (0..<Self.wordBits).filter { word & 1 << UInt32($0) != 0 } }

            flags = Set(
                (0..<Self.flagWords).flatMap { index in
                    bits(of: word(Self.flags + index * 4)).map { index * Self.wordBits + $0 }
                })
            livingEnemies = (0..<Self.enemyWords).map { word(Self.enemies + $0 * 4) }
            paperMaps = Set(bits(of: word(Self.paperMaps)))
            paperMap = state.u8(Layout.save + 0xa9)
            isRadioOn = word(Self.toggles) & 1 != 0
            isFlashlightOn = word(Self.toggles) & 2 == 0
            difficulty = Int(Int32(bitPattern: word(Self.settings)) >> Int32(Self.difficultyShift))
        }
    }

    // Offsets relative to s_DemoState. The save fields below use s_Savegame offsets.
    private enum Layout {
        static let size = 2048
        static let save = 0x100
        static let frameCount = 0x7f8
        static let seed = 0x7fc
    }

    package let id: Int
    package let bindings: Bindings
    package let map, room: Int
    package let equippedItem: Item
    package let inventory: [Item: Int]
    package let healthQ12, xQ12, zQ12, heading: Int
    package let initialSeed: UInt32
    package let story: Story
    package let frames: [Frame]

    init(id: Int, state: Data, playback: Data) throws {
        guard state.count == Layout.size else { throw FormatError("Invalid DEMO state size.") }
        // Normalize slices once before using zero-based offsets.
        let state = Data(state), playback = Data(playback)
        let count = state.u32(Layout.frameCount)
        let payloadSize = count * Frame.size
        // Some PAL files include one unused record. Never submit the padding as input.
        guard count > 0, playback.count == payloadSize || playback.count == payloadSize + Frame.size else {
            throw FormatError("Invalid PLAY length for demo \(id), expected \(count) records.")
        }

        self.id = id
        initialSeed = UInt32(state.u16(Layout.seed))
        bindings = Bindings(state)
        inventory = try Self.readInventory(state)
        story = Story(state)
        map = state.i8(Layout.save + 0xa4)
        room = state.i8(Layout.save + 0xa5)
        equippedItem = Item(id: state.u8(Layout.save + 0xaa))
        healthQ12 = state.i32(Layout.save + 0x240)
        xQ12 = state.i32(Layout.save + 0x244)
        heading = state.i16(Layout.save + 0x248)
        zQ12 = state.i32(Layout.save + 0x24c)
        frames = try (0..<count).map { try Frame(playback, index: $0, demo: id) }
    }

    private static func readInventory(_ state: Data) throws -> [Item: Int] {
        let capacity = 40
        let slotSize = 4
        let unusedItem = 0xff
        let slots = state.u8(Layout.save + 0xab)
        guard slots <= capacity else { throw FormatError("Invalid DEMO inventory size.") }
        var counts = [Item: Int]()
        for index in 0..<slots {
            let offset = Layout.save + index * slotSize
            let id = state.u8(offset)
            if id != unusedItem { counts[Item(id: id)] = state.u8(offset + 1) }
        }
        return counts
    }
}

extension DemoRecording {
    /// DEMO_FILE_INFOS: the demos of the PAL title, in their order.
    package static let titleSequence = [0xc, 0xd, 0x3, 0x5]
}

extension Library {
    package func demoRecording(_ id: Int) throws -> DemoRecording {
        guard (0..<16).contains(id) else { throw FormatError("Invalid PAL demo ID.") }
        let suffix = String(format: "%04X.DAT", id)
        return try DemoRecording(id: id, state: file("MISC/DEMO" + suffix), playback: file("MISC/PLAY" + suffix))
    }
}
