import Foundation

/// Variables of the main program in SLES-01514 and the places in them, as far as maps read or change them.
enum ConsoleLayout {
    /// Pointers and variables by their addresses.
    enum Address {
        static let savegamePointer: UInt32 = 0x8002_5878, padPointer: UInt32 = 0x8002_587c
        /// `g_GameWorkPtr`, and `g_GameWorkConst` with the same value for those who only read.
        static let gamePointer: UInt32 = 0x8002_5884, constantGamePointer: UInt32 = 0x8002_5874
        static let savegame: UInt32 = 0x800b_c024, game: UInt32 = 0x800b_bd18
        static let work: UInt32 = 0x800b_95b0
        static let eventData: UInt32 = 0x800b_c3c8
        /// `g_MapEventLastUsedItem`, zero without one.
        static let usedItem: UInt32 = 0x800a_9618
        /// `g_DeltaTime`, which a scene can stop, and `g_DeltaTimeRaw`, which it cannot.
        static let worldTime: UInt32 = 0x800b_52b0, realTime: UInt32 = 0x800a_8bc8
        /// `g_GravitySpeed`: what a picture adds to the speed of a thing that falls.
        static let gravity: UInt32 = 0x800b_92b8
        /// `g_IntervalVBlanks`
        static let pictureLength: UInt32 = 0x800a_8bcc
        /// `g_VBlanks`: how many fields the last picture has taken, by which the credits move.
        static let lastPictureLength: UInt32 = 0x800b_5224
        static let fade: UInt32 = 0x800b_c300, fadeSpeed: UInt32 = 0x800b_5220
        /// `g_Screen_BackgroundImgGamma`
        static let pictureLight: UInt32 = 0x800a_8a34
        /// `g_Player_DisableControl`
        static let isHarryDirected: UInt32 = 0x800a_e80d
        static let harryBaseClips: UInt32 = 0x800a_e820
        /// `FS_BUFFER_4`: the keys that Harry has besides those of every map.
        static let harryKeys: UInt32 = 0x8012_4384
        /// `g_MonsterCybil_ExtraModel` in MAP6_S04: the upper half of Cybil under the parasite.
        static let cybilTorso: UInt32 = 0x800e_f23c
        /// `vcWork.watch_pos_y`: the height of the point that the camera looks at.
        static let targetHeight: UInt32 = 0x800b_95a4
        /// `vcWork.flags`
        static let cameraFlags: UInt32 = 0x800b_92c8
        /// `GsOUT_PACKET_P`, and `TEMP_MEMORY_ADDR`, where the shapes that a function draws by itself go. Nothing reads
        /// them there.
        static let packetPointer: UInt32 = 0x800c_6608, packets: UInt32 = 0x801a_2600
        /// `field_4` in `FS_BUFFER_1`: where the water of func_800D6490 splashes. Q8 metres
        static let sprayPlace: UInt32 = 0x801e_2604
    }

    /// `g_Screen_FadeStatus`
    enum Fade {
        static let states: UInt32 = 7, white: UInt32 = 8
        /// Both begin with the state that lets the fade start over.
        static let hides: ClosedRange<UInt32> = 2...3, reveals: ClosedRange<UInt32> = 6...7
        static let hidden: ClosedRange<UInt32> = 4...5
        /// Q12: a fade that takes one second.
        static let second: UInt32 = 1 << 12
    }

    /// `s_Savegame`
    enum Savegame {
        static let items: UInt32 = 0, itemSize: UInt32 = 4, itemCount = 40
        static let map: UInt32 = 0xa4, room: UInt32 = 0xa5, itemSlots: UInt32 = 0xab
        static let enemies: UInt32 = 0xb0, flags: UInt32 = 0x168, flagWords = 52
        /// `currentEndingFlags`: one bit for the ending that the player has just seen.
        static let ending: UInt32 = 0x27a
        static let health: UInt32 = 0x240, difficulty: UInt32 = 0x260, difficultyShift: UInt32 = 28
        static let fullHealth: UInt32 = 100 << 12
        static let noItem: UInt8 = 0xff
    }

    /// `s_GameWork`
    enum Game {
        static let accept: UInt32 = 0x00, cancel: UInt32 = 0x02, skip: UInt32 = 0x04
        /// `config.extraViewCtrl` and `config.extraViewMode`, a byte each.
        static let reversesView: UInt32 = 0x28, usesSelfView: UInt32 = 0x29
        /// `config.extraOptionsEnabled`: the endings that the player has seen, by their bits in `e_GameEndingFlags`.
        static let endings: UInt32 = 0x27
        static let pad: UInt32 = 0x38
        /// `buttonFlags` of a pad.
        static let held: UInt32 = 0x0c, clicked: UInt32 = 0x10, pulsed: UInt32 = 0x18
        /// `normalizedSticks`: the left one, to the right and down.
        static let stick: UInt32 = 0x26
    }

    /// `vwViewPointInfo` and the matrices that follow from it.
    enum View {
        /// `worldpos` and `worldang` of `vwViewPointInfo`.
        static let position: UInt32 = 0x800c_2e40, angles: UInt32 = 0x800c_2e4c
        /// `VwCrdVwMat`, `VwCrdWsRotMat` and `GsWSMATRIX`
        static let cameraToWorld: UInt32 = 0x800c_2e58, turnToScreen: UInt32 = 0x800c_2e78
        static let worldToScreen: UInt32 = 0x800c_65b0
        /// The offset in a `MATRIX`.
        static let matrixOffset: UInt32 = 20
        /// The height in `GsIDMATRIX2`, which only European discs have.
        static let stretch: Float = 1.0625
    }

    /// `VC_FLAGS`, as far as maps read them.
    enum CameraFlag {
        /// `VC_PRS_F_VIEW_F` and `VC_OLD_PRS_F_VIEW_F`
        static let viewButton: UInt32 = 1 << 9, lastViewButton: UInt32 = 1 << 10
    }

    /// `s_SysWork`
    enum Work {
        static let state: UInt32 = 0x08, steps: UInt32 = 0x0c, stepCount = 3, counter: UInt32 = 0x24
        static let stepData: UInt32 = 0x28, stepDataCount = 2
        static let bars: UInt32 = 0x30
        static let harry: UInt32 = 0x4c, harryExtra: UInt32 = 0x174
        static let enemies: UInt32 = 0x1a0, enemyCount = 6
        /// `playerBoneCoords`, rows of `GsCOORDINATE2`.
        static let harryBones: UInt32 = 0x890, boneSize: UInt32 = 0x50, harryBoneCount = 18
        /// `npcBoneCoordBuffer`
        static let characterBones: UInt32 = 0xfc0
        /// `coord.t` and `workm` in a `GsCOORDINATE2`.
        static let boneOffset: UInt32 = 0x18, boneMatrix: UInt32 = 0x24
        static let enemySlots: UInt32 = 0x2280, usualEnemySlots: UInt8 = 5
        /// `bgmStatusFlags`, whose lowest bit keeps the world out of the picture.
        static let pictureFlags: UInt32 = 0x22a0
        /// BgmStatusFlag_VoiceDialog, the mark of Event_DisplayMapMsgWithAudio in `bgmStatusFlags`.
        static let voicedMessage: UInt32 = 1 << 5
        static let sceneFlags: UInt32 = 0x22a4
        static let answerFlags: UInt32 = 0x2350, silentAnswer: UInt32 = 0xf0
        /// `lightBoneCoord`: the bone that carries the lamp. Zero for a lamp in the world.
        static let lampBone: UInt32 = 0x235c
        static let lampPosition: UInt32 = 0x2360, lampPitch: UInt32 = 0x2370, lampYaw: UInt32 = 0x2372
        /// Q12. World_Init begins with the full one.
        static let lampIntensity: UInt32 = 0x2378, fullLamp: UInt32 = 0x1000
    }

    /// `s_SubCharacter`
    enum Motions {
        /// `s_AnmHeader.activeBoneFlags`: the bones that Anim_BonesUpdate moves, a bit for each.
        static let activeBones: UInt32 = 0x08, allBones = UInt32.max
        /// The first bone that only the upper half of a person has: HARRY_UPPER_BODY_BONE_MASK.
        static let chest: UInt32 = 1 << 1
    }

    enum Character {
        static let size: UInt32 = 0x128
        /// `s_Model`
        static let kind: UInt32 = 0, control: UInt32 = 0x02, start: UInt32 = 0x03
        /// The last `e_CharaId` of an enemy.
        static let lastEnemy: UInt8 = 24, anyEnemy: UInt8 = 2
        /// `Chara_Mumbler`
        static let mumbler: UInt8 = 9
        /// `s_ModelAnim`
        static let clip: UInt32 = 0x04, firstMapClip: UInt32 = 0x05, clipFlags: UInt32 = 0x06
        static let clipTime: UInt32 = 0x08, clipKey: UInt32 = 0x0c, clipShare: UInt32 = 0x0e
        static let baseClips: UInt32 = 0x10, mapClips: UInt32 = 0x14
        /// `AnimFlag_Unlocked`
        static let runs: UInt16 = 1
        static let x: UInt32 = 0x18, y: UInt32 = 0x1c, z: UInt32 = 0x20
        static let pitch: UInt32 = 0x24, yaw: UInt32 = 0x26, roll: UInt32 = 0x28
        /// `field_40`, the row in the table of the enemies.
        static let row: UInt32 = 0x40
        static let health: UInt32 = 0xb0
        /// `timer_C6`, Q12: how much of the light on the model is gone.
        static let fade: UInt32 = 0xc6
        /// The byte whose lower half is `collision.state`, an `e_CharaCollisionState`. With `CharaCollisionState_Default`
        /// neither walls nor the floor hold somebody back, and Harry begins with `CharaCollisionState_Npc`.
        static let collision: UInt32 = 0xe1, collisionMask: UInt8 = 15, passes: UInt8 = 5, usualCollision: UInt8 = 3
        /// `s_PropsPlayer.floorHeight`: the floor that Harry last stood on in play.
        static let lastFloor: UInt32 = 0xec
        /// `s_PropsMonsterCybil`: what she is up to, the clip of her legs with ``rideClip`` on a horse, and the horse.
        static let cybilState: UInt32 = 0xe8, cybilClip: UInt32 = 0xec, cybilHorse: UInt32 = 0xfe
        static let rideClip: UInt16 = 12
        /// The flags of `s_PropsHangedScratcher`, and HangedScratcherFlag_7: a scene lets it go.
        static let scratcherFlags: UInt32 = 0xe8, released: UInt8 = 1 << 7
        /// Any `controlState` but zero, with which an enemy begins anew.
        static let hasBegun: UInt8 = 1
        /// `s_PropsTwinfeeler.flags`
        static let feelerFlags: UInt32 = 0x114
        /// `s_PropsPlayer.field_10D`: 1 if Harry last fell backward.
        static let lastFall: UInt32 = 0x10d
        /// `s_PropsPlayer.moveSpeed`
        static let walkingSpeed: UInt32 = 0x126
    }

    /// The things before the camera of the inventory.
    enum Thing {
        /// `g_Items_Transforms`, rows of `GsCOORD2PARAM`, and `g_Items_Coords`, rows of `GsCOORDINATE2`.
        static let transforms: UInt32 = 0x800c_31d8, coordinates: UInt32 = 0x800c_3438
        static let transformSize: UInt32 = 0x28, coordinateSize: UInt32 = 0x50
        /// In a `GsCOORD2PARAM`.
        static let scale: UInt32 = 0x00, turn: UInt32 = 0x10
        /// `coord.t` and `param` in a `GsCOORDINATE2`.
        static let position: UInt32 = 0x18, transform: UInt32 = 0x44
        /// `D_800A8C58`: the record of the picture that the scenes give their own things.
        static let picture: UInt32 = 0x800a_8c58
        /// In a `s_FsImageDesc`.
        static let texelX: UInt32 = 2, texelY: UInt32 = 3, paletteRow: UInt32 = 6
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

    /// The table of the particles, whose rows are an `s_Particle` each.
    enum Particle {
        static let size: UInt32 = 0x14
        /// `field_A`: a value of `e_ParticleType`, or zero for a free row.
        static let kind: UInt32 = 0x0a
        /// `g_Particle_ActiveCount`: where the next free row is looked for.
        static let next: UInt32 = 0x800c_39f8
        /// `D_800C4414`: what else of the particles is on.
        static let flags: UInt32 = 0x800c_3a04, fireBurns: UInt32 = 1 << 0, waterRuns: UInt32 = 1 << 3
        /// The light on the lighthouse, ``Header/drawLighthouse``.
        static let lighthouseShines: UInt32 = 1 << 5
        /// func_8005E89C: every picture of all particles.
        static let update: UInt32 = 0x8005_e324, updateEnd: UInt32 = 0x8005_efe4
        /// func_80064F04 leaves a round light, and func_80064FC0 draws it.
        static let glow: UInt32 = 0x8006_49a4, drawGlow: UInt32 = 0x8006_4a60, glowEnd: UInt32 = 0x8006_4d94
        /// `field_0` of the `s_func_8005E89C` in the scratchpad: the place that the points are counted from, Q8.
        static let origin: UInt32 = 0x1f80_0000
        /// `field_2C` in the same place: how far away the screen is, in pixels.
        static let screenDistance: UInt32 = 0x2c
    }

    /// `s_MapOverlayHdr`, from the start of the overlay.
    enum Header {
        static let room = 0x08, music = 0x14, functions = 0x24, events = 0x28, eventSize = 12
        static let harryClips = 0x38
        /// `initWorldObjects`, `updateWorldObjects` and `func_44`, which is what some maps draw themselves.
        static let initObjects = 0x40, updateObjects = 0x44, updateShapes = 0x48
        /// `npcSpawnEvent`
        static let spawnEvent = 0x4c
        /// `func_B8` and `func_BC`
        static let directHarry = 0xbc, moveHarry = 0xc0
        /// `charaUpdateFuncs`, by `e_CharaId`.
        static let characters = 0x198, characterCount = 45
        /// `weatherParticleSystemUpdate`: the rain and the snow of the map.
        static let weather = 0x16c
        /// `particleEnviromentSet`: which of them falls.
        static let weatherChoice = 0x170
        /// `func_174`: from which one to which other it turns.
        static let weatherChange = 0x178
        static let hiddenTarget = 0x10c
        /// `particleBuffer` and `particleBufferSize`
        static let particles = 0x50, particleCount = 0x54
        /// `func_64` and `func_68`: a flame and a spark. sharedFunc_800CB040 and sharedFunc_800CB884 of fire.c.
        static let drawFlame = 0x68, drawSpark = 0x6c
        /// `func_80` and `func_84`: a fume waits and rises.
        static let waitFume = 0x84, drawFume = 0x88
        /// `func_8C`: a shard of glass, sharedFunc_800CD1F8_0_s01.
        static let drawGlass = 0x90
        /// `func_90`: what shines on the water where a key lies, func_800CB25C.
        static let drawShine = 0x94
        /// `func_98`, `func_A4` and `func_B4`: what floats on the water, where it splashes, and a light in the sky.
        static let drawWater = 0x9c, drawSplash = 0xa8, drawLight = 0xb8
        /// `func_A8`: the light on the lighthouse with the trail that the picture leaves there, func_800D2364.
        static let drawLighthouse = 0xac
        static let enemyGroups = 0x24c, enemies = 0x250
        static let end = 0x250 + EnemyRow.count * EnemyRow.size

        static func address(_ place: Int) -> UInt32 { UInt32(MapEvent.overlayBase + place) }
    }
}
