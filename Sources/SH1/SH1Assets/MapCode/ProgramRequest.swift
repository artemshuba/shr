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

    /// The answer is a ``MessageAnswer``. A silent one makes no sound as Harry agrees.
    case message(Int, isSilent: Bool)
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
    /// A thing turns before the camera. The answer is 1 once it is there.
    case closeUp(item: Int)

    // MARK: Things

    case give(item: Int, count: Int)
    /// The answer is 1 if Harry had it.
    case use(item: Int)
    case showWeapon(Bool)
    case keepAutosave

    // MARK: Camera

    case eye(SIMD3<Float>, cuts: Bool)
    /// The limits of the turn are in turns per second.
    case target(SIMD3<Float>, limits: SIMD2<Float>, cuts: Bool)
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
    /// The answer is the balance of a sound at a place, from -127 to 127.
    case balance(of: SIMD3<Float>)
    /// A foot of Harry lands.
    case step(Int, volume: Int, pitch: Int)
    /// The controller shakes, by the number of the script in `e_VibScriptIdx`. 128 is the usual strength.
    case shake(script: Int, strength: Int)

    // MARK: Light and world

    case flashlight(Bool)
    /// The numbers of the light without and with the flashlight.
    case lights(SIMD2<Int>)
    /// The light goes over to another one, as far as ``ProgramState/lightShare`` says.
    case lightChange(SIMD2<Int>)
    case surfaces(on: Int, off: Int)
}
