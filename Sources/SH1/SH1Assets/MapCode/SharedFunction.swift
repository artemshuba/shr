/// The functions of the main program that SHR knows when a map calls them, by their address in SLES-01514.
///
/// The comment behind an address is the name in the decompilation, in `sym.main.txt`, `sym.bodyprog.txt` or
/// `sym.stf_roll.txt` of `configs/EUR`.
package enum SharedFunction: UInt32, Sendable {
    // What an event shows.
    /// Where the text for the makers of the game goes, which SHR does not show.
    case debugTextPlace = 0x8003_1760  // Text_Debug_PositionSet
    case debugText = 0x8001_2f1c  // printf
    case messageWithSound = 0x8008_6bc8  // Event_DisplayMapMsgWithSfx
    case picture = 0x8008_6d4c  // Event_DisplayBgTexture
    case messageOverPicture = 0x8008_6f40  // Event_DisplayMapMsgWithBg
    case messageOverDimmedPicture = 0x8008_7120  // Event_DisplayMapMsgWithDimmedBg
    case itemTake = 0x8008_7398  // Event_ItemTake
    case commonItemTake = 0x8008_75dc  // Event_CommonItemTake
    case paperMapTake = 0x8008_76d4  // Event_PaperMapTake
    case itemRemove = 0x8004_e764  // Player_ItemRemove
    case message = 0x8003_5ed0  // Gfx_MapMsg_Draw

    // Files, which SHR reads as it needs them.
    case readPicture = 0x8001_0f7c  // Fs_QueueStartReadTim
    case seekFile = 0x8001_0f14  // Fs_QueueStartSeek
    case waitForFiles = 0x8001_0eac  // Fs_QueueWaitForEmpty
    case areFilesLoaded = 0x8001_0e64  // Fs_QueueChunksLoad
    case loadFile = 0x8001_0f48  // Fs_QueueStartRead
    /// Only the letters of the credits ask, for the place of their file in the memory. Nothing is read there.
    case fileSize = 0x8001_0b04  // Fs_GetFileSize
    case isFileLoaded = 0x8001_0e38  // Fs_QueueIsEntryLoaded
    case loadVoice = 0x8004_6d00  // Sd_XaPreLoadAudioPreTaskAdd
    case fileCount = 0x8001_0e48  // Fs_QueueGetLength
    case loadItemModel = 0x8005_351c  // GameFs_UniqueItemModelLoad
    case prepareItemModel = 0x8005_4418  // func_80054A04

    // Pictures in the place of the world.
    case drawPicture = 0x8003_0d10  // Screen_BackgroundImgDraw
    case blendPictures = 0x8003_1040  // Screen_BackgroundImgTransition
    case drawFlatPicture = 0x8003_1320  // Screen_BackgroundImgDrawBlackFadeIn
    case setScreen = 0x8003_1c8c  // Screen_Init
    case swapBuffers = 0x8009_4ba8  // GsSwapDispBuff
    case waitForDrawing = 0x8001_8458  // DrawSync
    case clearImage = 0x8001_85dc  // ClearImage
    case setDrawArea = 0x8001_921c  // SetDrawArea
    case setDrawOffset = 0x8001_929c  // SetDrawOffset
    case setDrawMode = 0x8001_932c  // SetDrawMode
    case setShadedSquare = 0x8009_4058  // SetPolyG4
    case putImage = 0x8001_8704  // LoadImage
    case keepImage = 0x8001_8764  // StoreImage
    case openImage = 0x8001_685c  // OpenTIM
    case readImage = 0x8001_686c  // ReadTIM
    case drawPaperMap = 0x8006_8d64  // PaperMap_DrawScaled
    case drawMarks = 0x8006_88cc  // func_80068E0C
    case drawHarryOnMap = 0x8006_73cc  // func_80067914
    case drawFrames = 0x8008_7f50  // PaperMap_ExpandingBoxesDraw
    case drawCursor = 0x8008_7d98  // Gfx_CursorDraw

    // Things.
    case turnItem = 0x8005_44ec  // Gfx_PickupItemAnimate
    case addItem = 0x8005_46c0  // Inventory_AddSpecialItem
    case showWeapon = 0x8003_ca64  // func_8003D01C
    case hideWeapon = 0x8003_ca84  // func_8003D03C
    /// Something else in the place of the weapon, and the weapon again.
    case holdItem = 0x8003_c7e8  // WorldGfx_PlayerHeldItemSet
    case holdWeapon = 0x8003_c7b4  // WorldGfx_PlayerPrevHeldItem
    /// Other parts of a character show, such as a hand with a thing in it.
    case swapMesh = 0x8003_d7c8  // WorldGfx_CharaMeshSwap
    case windDownWeapon = 0x8004_be1c  // Game_GasWeaponSfxUpdate
    case keepAutosave = 0x8003_9ab8  // func_8003A16C
    /// The time that Harry has played, which SHR counts itself.
    case countTime = 0x8004_c194  // Game_TimerUpdate

    // Things before the camera of the inventory, which ThingReader reads.
    case setThingCamera = 0x8004_b404  // ItemScreen_CameraSet
    case turnThingCamera = 0x8004_b4ac  // func_8004BBF4
    case prepareThingModels = 0x8004_b574  // GameFs_TmdDataAlloc
    case turnThing = 0x8004_b594  // ItemScreen_ItemRotate
    case drawThing = 0x8004_b62c  // ItemScreen_ItemDraw
    case linkThing = 0x8005_4134  // Gfx_Items_Display
    case placeThing = 0x8005_4290  // func_8005487C
    /// How the flat shapes around the things mix with the picture. All of them add to it.
    case mixShapes = 0x8005_1a9c  // Gfx_Primitive2dTextureSet
    case setLight = 0x8009_5128  // GsSetFlatLight
    case setLightMode = 0x8009_5698  // GsSetLightMode
    case setAmbientLight = 0x8009_5718  // GsSetAmbient

    // The camera.
    case cameraFlags = 0x8008_07dc  // vcWorkSetFlags
    case cameraTarget = 0x8008_0810  // vcUserWatchTarget
    case cameraEye = 0x8008_08a0  // vcUserCamTarget
    case releaseCamera = 0x8008_0ab4  // vcReturnPreAutoCamWork
    case projection = 0x8008_0940  // vcChangeProjectionValue
    /// The camera takes the direction of a bone.
    case lookFromBone = 0x8008_073c  // Vc_SetLookAtMatFromBoneCoord
    /// The camera sees what Harry sees, from right behind his head.
    case lookFromHead = 0x8003_fc04  // Vc_UpdateLookAtPointSetAlt
    case runCamera = 0x8008_0b9c  // vcExecCamera
    /// Whether the camera has not jumped since the last picture.
    case isCameraSteady = 0x8003_fbc8  // vcRetCamMvSmoothF

    // Sounds.
    case soundCall = 0x8004_54c0  // SD_Call
    /// Whether a voice is on.
    case audioState = 0x8004_556c  // Sd_AudioStreamingCheck
    /// Whether a song still fades out.
    case musicState = 0x8004_560c  // Sd_MidiChannelTaskGet
    /// Whether a song differs from the one that is on.
    case isOtherSong = 0x8003_51c0  // Sd_ActiveBgmCheck
    case setSong = 0x8003_51f4  // Sd_BgmSet
    /// The layers of a song fall silent. SHR knows them by the rules of the map.
    case muteLayers = 0x8003_5734  // Bgm_LayerGlobalVariablesMute
    /// The noise of the radio, which SHR takes from the enemies around Harry.
    case resetRadio = 0x8003_6aa0  // Game_RadioNoiseReset
    case stopRadio = 0x8003_6ad4  // Game_RadioSoundStop
    case plainSound = 0x8004_5a8c  // Sd_SfxPlay
    case adjustSound = 0x8004_5e04  // Sd_SfxAttributesUpdate
    case stopSound = 0x8004_6350  // Sd_SfxStop
    case soundBalance = 0x8004_049c  // Vc_StereoBalanceGet
    case placedSound = 0x8005_d6a0  // Sfx_WithFlagsPlay
    case stepSound = 0x8005_d7c8  // Sfx_WithPitchPlay
    case adjustPlacedSound = 0x8005_d890  // Sfx_WithFalloffAndPitchPlay
    // The controller shakes.
    case rumble = 0x8008_9098  // Vibration_RumbleStrength
    case shake = 0x8008_8e84  // Vibration_Play
    case shakeWithStrength = 0x8008_8ebc  // Vibration_PlayStrength
    case shakeForLanding = 0x8008_9050  // Vibration_LandingRumble
    case shakeHard = 0x8008_90bc  // Vibration_StrongRumble
    case shakeOnce = 0x8008_90e0  // Vibration_Rumble
    /// The sounds of a map are there with it.
    case loadAmbience = 0x8003_52b4  // Sd_AmbienceControl

    // The floor, the walls and the bodies.
    /// What is in the way of a ray.
    case wallAhead = 0x8006_d800  // func_8006DC18
    case wallOnRay = 0x8006_d4f4  // Ray_GeomTraceGet
    case bodyOnRay = 0x8006_d5f0  // Ray_GeomAndCharaTraceGet
    /// Hits belong to the fight, which SHR runs itself.
    case attack = 0x8008_9cc8  // Combat_AttackPerform
    case protectHarry = 0x8007_ee38  // Player_DisableDamage
    case muzzle = 0x8006_2ecc  // func_8006342C
    case floorSurface = 0x8006_95e0  // Collision_SurfaceGet
    case walls = 0x8006_970c  // Collision_WallDetect
    case turnBones = 0x8009_6a54  // Math_RotMatrixZxyNegGte
    case turnJoint = 0x8004_4958  // Bone_ExtraRotationSet
    case scaleBone = 0x8007_01cc  // Chara_ModelBoneScaleSet
    case moveBones = 0x8004_411c  // Anim_BonesUpdate
    /// The place of a bone in the world.
    case boneMatrix = 0x8004_9408  // Vw_CoordHierarchyMatrixCompute
    /// The file with the clips of the map, which SHR has read with it.
    case loadHarryClips = 0x8007_e74c  // GameFs_PlayerMapAnimLoad
    case resetHarryTurn = 0x8007_d2c8  // Player_FlexRotationYReset
    /// The sound of the weapon that Harry holds is there with it.
    case loadWeaponSound = 0x8007_ed34  // func_8007F14C

    // What a map puts into the world.
    /// The parts of a map around Harry, all of which SHR has.
    case loadSurroundings = 0x8003_bdf4  // WorldGfx_CloseRangeChunksInit
    case modelName = 0x8003_c340  // WorldObject_ModelNameSet
    case addObject = 0x8003_c374  // WorldObjects_Add
    case lightPresets = 0x8003_e7b4  // WorldEnv_PresetsSet
    case lightChange = 0x8003_e950  // WorldEnv_TransitionStart
    case flashlightOn = 0x8003_e6fc  // Game_TurnFlashlightOn
    case flashlightOff = 0x8003_e724  // Game_TurnFlashlightOff
    /// Whether a box is in the picture. SHR draws everything.
    case hideFlare = 0x8008_d01c  // LensFlare_LensFlareDisable
    case showFlare = 0x8008_d02c  // LensFlare_LensFlareEnable
    case surfacesOn = 0x8006_9414  // Collision_TriggerFlagBitsSet
    case surfacesOff = 0x8006_942c  // Collision_TriggerFlagBitsClear

    /// The song that the map starts with.
    case songChange = 0x8003_5d24  // Bgm_SongChange

    // Enemies.
    case spawn = 0x8008_8958  // Chara_Spawn
    case removeCharacter = 0x8008_8b74  // Chara_ModelCharaIdClear
    case loadCharacter = 0x8008_885c  // Chara_Load
    case loadCharacters = 0x8008_88ec  // Chara_ProcessLoads
    case prepareCharacter = 0x8008_8914  // Chara_BonesInit
    /// The places of models and clips in the memory of the console.
    case clearClips = 0x8003_413c  // Anim_CharaTypeAnimInfoClear
    case placeClips = 0x8003_4c50  // Fs_CharaAnimDataAlloc
    case placeModel = 0x8003_cffc  // WorldGfx_CharaLmBufferAssign
    case readModel = 0x8003_d128  // WorldGfx_CharaLoad
    case prepareModels = 0x8003_d3a4  // WorldGfx_CharaModelProcessAllLoads
    case modelImage = 0x8003_ce04  // Chara_FsImageCalc
    case spawnFlags = 0x8008_8bd4  // Chara_SpawnFlagsSet
    case spawnPosition = 0x8008_8c14  // Chara_SpawnPositionSet
    /// A character lets what is behind it through.
    case seeThrough = 0x8003_ceb0  // WorldGfx_CharaModelTransparentSet
    case mixModel = 0x8003_cf98  // WorldGfx_CharaModelMaterialSet

    case spillBlood = 0x8005_f138  // func_8005F6B0
    /// A pool of blood on the floor.
    case splashBlood = 0x8006_2090  // func_800625F4
    case clearParticles = 0x8005_e194  // func_8005E70C
    /// A place among the particles.
    case newParticle = 0x8005_e268  // Particle_FreeSlotGet

    /// The color of a shape in the light of the map, which only the changing ground asks for: ``PaintedGround``.
    case lightColor = 0x8005_5950  // func_80055ECC

    /// The color of a shape in the light that is everywhere, which the shards of glass ask for.
    case worldColor = 0x8005_5514  // func_80055A90

    // What SHR does not show yet.
    case fogColor = 0x8005_5914  // func_80055E90
    case fogDepth = 0x8005_598c  // func_80055F08
    /// How bright the lamp shines on a place.
    case lampShare = 0x8005_57fc  // func_80055D78
    /// The parts of a character that show, by their bones.
    case shownParts = 0x8003_b898  // WorldGfx_CharaModelBoneNodesGet
    /// The image that covers a surface of the map. The mall asks for that of the acid, which SHR draws itself.
    case surfaceImage = 0x8004_1bc0  // WorldMap_ActiveTextureInfoGet
    /// The people who have made the game, from STF_ROLL.BIN.
    case beginCredits = 0x801e_2e2c  // func_801E2E28
    case playCredits = 0x801e_2edc  // func_801E2ED8
    case endCredits = 0x801e_2fc4  // func_801E2FC0

    // The chip that draws.
    /// The library prepares itself.
    case preparePictures = 0x8009_a104  // _patch_gte
    case drawMode = 0x8001_9304  // SetDrawStp
    case addPrimitive = 0x8009_3f98  // AddPrim

    // The memory of the console.
    case clearMemory = 0x8001_222c  // bzero
    case fillMemory = 0x8001_223c  // memset

    // Mathematics, which needs an answer.
    case sine = 0x8009_6458  // Math_Sin
    case cosine = 0x8009_6478  // Math_Cos
    case squareRoot = 0x8009_6b34  // SquareRoot0
    case compareText = 0x8009_1a38  // strncmp
    case arcTangent = 0x8009_9f84  // ratan2

    /// Whether the story goes on without what this one shows.
    var isMissing: Bool {
        switch self {
        case .fogColor, .fogDepth, .shownParts: true
        default: false
        }
    }
}
