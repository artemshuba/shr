import SH1Assets
import SHCore

/// A scene that the functions of the map run from the disc, picture by picture.
struct ProgramScene: Sendable {
    /// What the answers to a scene depend on besides itself.
    struct Context {
        let story: MapStory
        /// Q12 seconds since the last picture.
        let raw: Int
        let keys: [PromptReader.Key]
        /// How many of each thing Harry has.
        let items: [Int: Int]
        /// The arrow for Harry on the paper map of a number.
        let harry: (Int) -> PaperMapPlace?
        /// The marks on the paper map of a number: that of one flag, or all that Harry has made.
        let marks: (Int, Int?) -> [PaperMapTables.Mark]
        /// The balance of a sound at a place.
        let balance: (SIMD3<Float>) -> Int
    }

    /// The slot of the function among those of the map.
    let slot: Int
    private(set) var text = ProgramText()
    private var item: ItemTurn?
    /// Whether this picture shows ``item``.
    private var showsItem = false
    /// What takes the place of the world in this picture.
    private(set) var picture: StoryPicture?
    /// What the last picture has asked for and the world has to do, in this order.
    private(set) var requests = [ProgramRequest]()
    /// Whether the last picture has stopped the time of the world.
    var holdsTime = false
    /// Whether the last picture has left the world out, which makes it a short one.
    var hidesWorld = false
    /// Harry's part, while the scene directs him.
    private(set) var figure: SceneFigure?
    private var motion: HarryMotion?

    var closeUp: ItemCloseUp? { showsItem ? item?.closeUp : nil }

    init(slot: Int) { self.slot = slot }

    // MARK: - The scene

    /// The next picture shows only what the scene asks for again.
    mutating func beginPicture() {
        text.beginPicture()
        picture = nil
        requests = []
        if !showsItem { item = nil }
        showsItem = false
    }

    mutating func answer(_ request: ProgramRequest, in context: Context) -> Int {
        switch request {
        case .message(let message, let isSilent):
            return text.read(message, isSilent: isSilent, from: context.story, raw: context.raw, keys: context.keys)
                .rawValue
        case .picture(let file, let light): picture = StoryPicture(.file(file), light: light)
        case .blend(let file, let last, let share):
            picture = StoryPicture(.blend(file, over: last, share: Double(share) / 4096))
        case .paperMap(let file, let view): picture = StoryPicture(.map(SceneMap(file: file, view: view)))
        case .marks(let map, let flag, let shade, let view):
            let marks = SceneMap.Marks(map: map, marks: context.marks(map, flag), shade: shade, view: view)
            changeMap { $0.marks.append(marks) }
        case .harryOnMap(let map, _): changeMap { $0.harry = context.harry(map) }
        case .frames(let progress, let from, let to):
            changeMap { $0.frames = SceneMap.Frames(progress: progress, from: from, to: to) }
        case .closeUp(let item): return turn(item, raw: context.raw) ? 1 : 0
        case .use(let item):
            requests.append(request)
            return context.items[item, default: 0] > 0 ? 1 : 0
        case .balance(let place): return context.balance(place)
        default: requests.append(request)
        }
        return 0
    }

    private mutating func changeMap(_ change: (inout SceneMap) -> Void) {
        guard case .map(var map) = picture?.subject else { return }

        change(&map)
        picture = StoryPicture(.map(map))
    }

    /// - Returns: Whether the thing has reached its size.
    private mutating func turn(_ number: Int, raw: Int) -> Bool {
        let thing = StoryItem(rawValue: number)
        if item?.item != thing { item = ItemTurn(thing) }
        item?.advance(raw: raw)
        showsItem = true
        return item?.isThere == true
    }

    // MARK: - Harry

    /// - Parameter pose: What Harry looks like before the scene has him.
    mutating func direct(_ motion: HarryMotion?, from pose: PoseSample) {
        defer { self.motion = motion }
        guard let motion else {
            figure = nil
            return
        }
        guard motion.clip.id != self.motion?.clip.id || motion.restarts(self.motion) else { return }

        let clip = motion.clip
        var next = figure ?? SceneFigure(holding: pose)
        next.play(SceneClip(keys: clip.keys, rate: clip.rate, loops: clip.loops, blendRate: clip.blendRate))
        figure = next
    }

    /// Between two pictures of the original Harry moves on.
    mutating func advanceHarry(seconds: Double) {
        if motion?.isHeld == false { _ = figure?.advance(seconds: seconds) }
    }
}

extension HarryMotion {
    /// Whether the same clip has begun again.
    fileprivate func restarts(_ last: Self?) -> Bool {
        guard let last else { return true }

        return !clip.loops && (key < last.key || share < last.share)
    }
}
