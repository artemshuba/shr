import Foundation

/// Variables of the main program in SLES-01514 and the places in them, as far as maps read or change them.
enum ConsoleLayout {
    /// Pointers and variables by their addresses.
    enum Address {
        static let savegamePointer: UInt32 = 0x8002_5878, padPointer: UInt32 = 0x8002_587c
        static let gamePointer: UInt32 = 0x8002_5884
        static let savegame: UInt32 = 0x800b_c024, game: UInt32 = 0x800b_bd18
        static let work: UInt32 = 0x800b_95b0
        static let eventData: UInt32 = 0x800b_c3c8
        /// `g_DeltaTime`, which a scene can stop, and `g_DeltaTimeRaw`, which it cannot.
        static let worldTime: UInt32 = 0x800b_52b0, realTime: UInt32 = 0x800a_8bc8
        /// `g_GravitySpeed`: what a picture adds to the speed of a thing that falls.
        static let gravity: UInt32 = 0x800b_92b8
        /// `g_IntervalVBlanks`
        static let pictureLength: UInt32 = 0x800a_8bcc
        static let fade: UInt32 = 0x800b_c300, fadeSpeed: UInt32 = 0x800b_5220
        /// `g_Screen_BackgroundImgGamma`
        static let pictureLight: UInt32 = 0x800a_8a34
        /// `g_Player_DisableControl`
        static let isHarryDirected: UInt32 = 0x800a_e80d
        static let harryBaseClips: UInt32 = 0x800a_e820
    }

    /// `s_Savegame`
    enum Savegame {
        static let items: UInt32 = 0, itemSize: UInt32 = 4, itemCount = 40
        static let map: UInt32 = 0xa4, room: UInt32 = 0xa5, itemSlots: UInt32 = 0xab
        static let enemies: UInt32 = 0xb0, flags: UInt32 = 0x168, flagWords = 52
        static let health: UInt32 = 0x240, difficulty: UInt32 = 0x260, difficultyShift: UInt32 = 28
        static let fullHealth: UInt32 = 100 << 12
        static let noItem: UInt8 = 0xff
    }

    /// `s_GameWork`
    enum Game {
        static let accept: UInt32 = 0x00, cancel: UInt32 = 0x02, skip: UInt32 = 0x04
        static let pad: UInt32 = 0x38
        /// `buttonFlags` of a pad.
        static let held: UInt32 = 0x0c, clicked: UInt32 = 0x10
    }

    /// `s_SysWork`
    enum Work {
        static let state: UInt32 = 0x08, steps: UInt32 = 0x0c, stepCount = 3, counter: UInt32 = 0x24
        static let stepData: UInt32 = 0x28, stepDataCount = 2
        static let bars: UInt32 = 0x30
        static let harry: UInt32 = 0x4c, harryExtra: UInt32 = 0x174
        static let enemies: UInt32 = 0x1a0, enemyCount = 6
        static let harryBones: UInt32 = 0x890
        static let enemySlots: UInt32 = 0x2280, usualEnemySlots: UInt8 = 5
        /// `bgmStatusFlags`, whose lowest bit keeps the world out of the picture.
        static let pictureFlags: UInt32 = 0x22a0
        static let sceneFlags: UInt32 = 0x22a4
        static let answerFlags: UInt32 = 0x2350, silentAnswer: UInt32 = 0xf0
        static let lampPosition: UInt32 = 0x2360, lampPitch: UInt32 = 0x2370, lampYaw: UInt32 = 0x2372
        static let lampIntensity: UInt32 = 0x2378
    }

    /// `s_SubCharacter`
    enum Character {
        static let size: UInt32 = 0x128
        static let kind: UInt32 = 0
        /// `s_ModelAnim`
        static let clip: UInt32 = 0x04, firstMapClip: UInt32 = 0x05, clipFlags: UInt32 = 0x06
        static let clipTime: UInt32 = 0x08, clipKey: UInt32 = 0x0c, clipShare: UInt32 = 0x0e
        static let baseClips: UInt32 = 0x10, mapClips: UInt32 = 0x14
        static let x: UInt32 = 0x18, y: UInt32 = 0x1c, z: UInt32 = 0x20, yaw: UInt32 = 0x26
        static let health: UInt32 = 0xb0
        /// `s_PropsPlayer.moveSpeed`
        static let walkingSpeed: UInt32 = 0x126
    }

    /// `s_AnimInfo`
    enum Clip {
        static let size: UInt32 = 0x10
        static let player: UInt32 = 0x00, hasOwnRate: UInt32 = 0x05, next: UInt32 = 0x06, rate: UInt32 = 0x08
        static let first: UInt32 = 0x0c, last: UInt32 = 0x0e
    }

    /// `s_SpawnInfo`
    enum EnemyRow {
        static let count = 32, group = 16, size = 12
        static let character: UInt32 = 4, yaw: UInt32 = 5, start: UInt32 = 6, difficulty: UInt32 = 7, z: UInt32 = 8
    }

    /// `s_MapOverlayHdr`, from the start of the overlay.
    enum Header {
        static let room = 0x08, music = 0x14, functions = 0x24, events = 0x28, eventSize = 12
        static let harryClips = 0x38
        static let initObjects = 0x40, updateObjects = 0x44, spawnEvent = 0x4c
        static let directHarry = 0xbc
        static let hiddenTarget = 0x10c
        static let enemyGroups = 0x24c, enemies = 0x250
        static let end = 0x250 + EnemyRow.count * EnemyRow.size

        static func address(_ place: Int) -> UInt32 { UInt32(MapEvent.overlayBase + place) }
    }
}
