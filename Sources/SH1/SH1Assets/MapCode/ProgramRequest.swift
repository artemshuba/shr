import simd

/// What a function of a map asks the game for. The numbers mean what they do on the disc. Places are in metres on the axes
/// of the renderer.
package enum ProgramRequest: Sendable, Equatable {
    /// What the function hears back about a message.
    package enum MessageAnswer: Equatable, Sendable {
        /// A page begins.
        case turns
        case goesOn
        /// The end of a message.
        case ends
        /// The place of the answer to a question, from zero.
        case answers(Int)

        package var rawValue: Int {
            switch self {
            case .turns: -1
            case .goesOn: 0
            case .ends: 1
            case .answers(let place): place + 1
            }
        }
    }

    /// The part of a paper map that fills the picture. The scale is Q12, and a smaller one brings the map closer.
    package struct MapView: Sendable, Equatable {
        package let scroll: SIMD2<Int>
        package let scale: Int

        package init(scroll: SIMD2<Int>, scale: Int) {
            self.scroll = scroll
            self.scale = scale
        }
    }

    /// The position and the size of a rectangle in a picture of 320 by 240 with its origin in the middle.
    package struct Box: Sendable, Equatable {
        package let origin, size: SIMD2<Int>

        package init(origin: SIMD2<Int>, size: SIMD2<Int>) {
            self.origin = origin
            self.size = size
        }
    }

    // MARK: Text and pictures

    /// The answer is a ``MessageAnswer``. A silent one makes no sound as Harry agrees. Every page of a voiced one waits
    /// for its voice.
    case message(Int, isSilent: Bool, isVoiced: Bool)
    /// A picture of the disc in the place of the world. The light is a share of 128.
    case picture(file: Int, light: Int)
    /// One picture over another. The share of the first is Q12.
    case blend(file: Int, over: Int, share: Int)
    case paperMap(file: Int, MapView)
    /// What Harry has written on a paper map: all of it, or the mark of one flag with a share of its ink of 128.
    case marks(map: Int, flag: Int?, shade: Int, MapView)
    /// Where Harry is on a paper map.
    case harryOnMap(map: Int, MapView)
    /// The blue frames between two rectangles. The progress is Q12.
    case frames(progress: Int, from: Box, to: Box)
    /// The cursor of the menus, by its middle in a picture of 320 by 240 with its origin in the middle.
    case cursor(at: SIMD2<Int>)
    /// Things of the scene's own in the place of the world.
    case things(ThingPicture)
    /// Pieces of pictures over the one that this picture shows, in the order in which they cover each other.
    case faces([PictureFace])
    /// A thing turns before the camera. The answer is 1 once it is there.
    case closeUp(item: Int)

    // MARK: Things

    case give(item: Int, count: Int)
    /// The answer is 1 if Harry had it.
    case use(item: Int)
    case showWeapon(Bool)
    /// Harry holds something instead of his weapon. Nil for the weapon again.
    case hold(item: Int?)
    /// Harry moves by the keys of a file of the disc instead of those of the map.
    case heroKeys(file: Int)
    case keepAutosave

    // MARK: Camera

    case eye(SIMD3<Float>, limits: CameraLimits.Move, cuts: Bool)
    case target(SIMD3<Float>, limits: CameraLimits.Turn, cuts: Bool)
    /// The camera stands at a place and has the axes of a bone of Harry.
    case lookFromBone(SIMD3<Float>, axes: simd_float3x3)
    /// The distance to the picture, in the lines of the original. It holds until the camera is released.
    case projection(Int)
    case releaseCamera(cuts: Bool)

    // MARK: Sounds

    /// SD_Call: a sound, a voice, a song or a command.
    case call(Int)
    /// The volume has 255 at most.
    case sound(Int, at: SIMD3<Float>, volume: Int, fades: Bool)
    /// A sound without a place. The balance goes from -127 to 127, and the attenuation up to 255.
    case plainSound(Int, balance: Int, attenuation: Int)
    /// Changes a sound that is on.
    case adjustSound(Int, balance: Int, attenuation: Int, pitch: Int)
    /// Changes a sound that is on. It is silent from the range on, in metres.
    case adjustPlacedSound(Int, at: SIMD3<Float>, volume: Int, range: Float, pitch: Int)
    case stopSound(Int)
    /// The answer is a state of Sd_AudioStreamingCheck.
    case voiceState
    /// The disc goes to a voice that comes soon, by its number for SD_Call.
    case prepareVoice(Int)
    /// A song begins, by its number.
    case song(Int)
    /// The answer is 1 if another song than this one is on.
    case isOtherSong(Int)
    /// The answer is 1 until the song has faded out.
    case isMusicFading
    /// The answer is the balance of a sound at a place, from -127 to 127.
    case balance(of: SIMD3<Float>)
    /// A foot lands, that of Harry or of somebody else.
    case step(Int, at: SIMD3<Float>, volume: Int, pitch: Int)
    /// The controller shakes, by the number of the script in `e_VibScriptIdx`. 128 is the usual strength.
    case shake(script: Int, strength: Int)

    // MARK: Light and world

    case flashlight(Bool)
    /// The rays of the lamp that shine into the camera.
    case flare(Bool)
    /// The numbers of the light without and with the flashlight.
    case lights(SIMD2<Int>)
    /// The light goes over to another one, as far as ``ProgramState/lightShare`` says.
    case lightChange(SIMD2<Int>)
    /// The answer is how much of the lamp gets to a place, in 1/128: ``LampLevel``.
    case lampLevel(at: SIMD3<Float>)
    case surfaces(on: Int, off: Int)
    /// The answer is the floor at a place on the map: ``ProgramFloor/answer``.
    case floor(at: SIMD2<Float>)
    /// Other weather begins at once.
    case weather(MapClimate.Weather)
    /// The snow slowly turns into rain.
    case rainBegins
    /// An enemy that SHR moves comes.
    case spawn(EnemySpawn)
    /// A scene lets the enemy of a row go, which has waited until now.
    case release(row: Int)
    /// The enemy of a row begins anew, somewhere else.
    case restart(EnemySpawn)

    /// Somebody bleeds without a wound, or Harry pours something out.
    case spill(at: SIMD3<Float>, isLiquid: Bool)
    /// A blow or a shot of a scene draws blood.
    ///
    /// - Parameters:
    ///   - body: Where the one who bleeds is.
    ///   - size: How much blood there is, as Combat_HitApply counts it.
    ///   - kind: Whose blood it is, by its number there.
    ///   - sprays: Whether it is in the air as well. The scene of the bar takes that away at once if it is skipped.
    case bleed(at: SIMD3<Float>, body: SIMD3<Float>, size: Int, kind: Int, sprays: Bool)
    /// A puff of dust stands on the floor.
    case dust(at: SIMD3<Float>)
    /// The larva begins to dig, out of the floor or into it.
    case dig(isUp: Bool, at: SIMD3<Float>)
    /// The dust and the marks of the larva go on, and its legs make new ones.
    case stirFloor(isUnderground: Bool)
    /// They all go.
    case clearFloor
    /// A pool of blood that is nobody's lies on the floor.
    ///
    /// - Parameters:
    ///   - size: Q8 metres from the middle to a side.
    ///   - kind: Whose blood it is, by its number in Combat_HitApply.
    ///   - isGrown: Whether it has its size at once.
    case pool(at: SIMD3<Float>, size: Int, kind: Int, isGrown: Bool)
    /// The blood and the smoke go.
    case clearBlood

    // MARK: The end of the game

    /// The song for the names of those who have made the game gets ready, by `e_GameEnding`.
    case prepareCredits(ending: Int)
    /// The song begins. The answer is 1 once it is on.
    case startCredits
    /// The names have the screen to themselves, and the game goes on after them. White hides the picture then, or black.
    case showCredits(isWhite: Bool)

    /// Whether it tells the camera what to show.
    package var isCamera: Bool {
        switch self {
        case .eye, .target, .lookFromBone, .projection, .releaseCamera: true
        default: false
        }
    }

    package var isSound: Bool {
        switch self {
        case .call, .sound, .plainSound, .adjustSound, .adjustPlacedSound, .stopSound, .step: true
        default: false
        }
    }
}
