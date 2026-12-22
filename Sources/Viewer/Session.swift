import AppKit
import DiscKit
import Observation

struct Clip: Identifiable {
    let id: String
    let range: ClosedRange<Int>
    let fps: Int

    init(_ name: String, _ range: ClosedRange<Int>, _ fps: Int) {
        id = name
        self.range = range
        self.fps = fps
    }

    static let hero = [
        Clip("Walk", 1...23, 22), Clip("Run", 26...45, 30), Clip("Walk backwards", 46...69, 23),
        Clip("Step left", 70...94, 30), Clip("Step right", 95...119, 30),
        Clip("Run left", 121...133, 20), Clip("Run right", 136...148, 20),
        Clip("Turn left", 180...192, 15), Clip("Turn right", 193...205, 15),
        Clip("Look around", 248...320, 7), Clip("Idle", 503...542, 10), Clip("Catch breath", 543...567, 15)
    ]
}

@MainActor @Observable
final class Session {
    var library: Library?
    var stage: Stage?
    var model: CharacterModel?
    private(set) var map: MapScene?
    private(set) var controlling = false
    @ObservationIgnored private var hero: CharacterModel?
    @ObservationIgnored private var player: TownPlayer?
    @ObservationIgnored var running = false
    @ObservationIgnored private var trackingHeading = true
    @ObservationIgnored private var lookDelay: Float = 0
    @ObservationIgnored private var cameraDistance: Float = 3.65
    var fog = false
    var fov: Float = 66
    private(set) var position = SIMD3<Float>.zero
    private(set) var keys = Set<Character>()
    var loading = false
    var error: String?
    var playing = false {
        didSet { if playing && !oldValue { firstTick = true } }
    }
    var smooth = true {
        didSet { refreshPose() }
    }
    @ObservationIgnored private var firstTick = false
    @ObservationIgnored private var cursor = PlaybackCursor(frame: 0)
    private(set) var frame = 0
    var clip = Clip("All frames", 0...1, 20)
    var speed = 1.0
    var showTexture = false
    var yaw: Float = 2.55
    var pitch: Float = 0.045
    var zoom: Float = 1

    var clips: [Clip] {
        guard let model else { return [] }
        var result = [Clip("All frames", 0...(model.frameCount-1), 20)]
        if model.name == "HERO" {
            result += Clip.hero.filter { $0.range.upperBound < model.frameCount }
        }
        return result
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.message = "Open Silent Hill (Europe) • SLES-01514 • BIN or BIN.ECM"
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ url: URL, initial: Location? = nil) {
        guard !loading else { return }
        playing = false
        stopMoving()
        loading = true
        Task {
            do {
                let (disc, hero) = try await Task.detached(priority: .userInitiated) {
                    let disc = try Library(url: url)
                    return (disc, try disc.model("HERO"))
                }.value
                if stage == nil { stage = try Stage(session: self) }
                library = disc
                self.hero = hero
                present(hero)
                UserDefaults.standard.set(url.path, forKey: "lastDisc")
                loading = false
                if let initial { select(initial) }
            } catch {
                loading = false
                self.error = error.localizedDescription
            }
        }
    }

    func select(_ name: String) {
        guard let library, name != model?.name || map != nil, !loading else { return }
        do { present(try library.model(name)) }
        catch { self.error = "\(name) · \(error.localizedDescription)" }
    }

    private func present(_ next: CharacterModel) {
        playing = false
        stopMoving()
        controlling = false
        player = nil
        map = nil
        model = next
        stage?.install(next)
        clip = clips.first(where: { $0.id == "Walk" }) ?? clips[0]
        frame = next.name == "HERO" && next.frameCount > 6 ? 6 : 0
        if ["DOG","DG2"].contains(next.name), next.frameCount > 30 { frame = 30 }
        cursor = PlaybackCursor(frame: frame)
        reset()
    }

    func select(_ location: Location) {
        guard let library, location != map?.location, !loading else { return }
        playing = false
        stopMoving()
        loading = true
        Task {
            defer { loading = false }
            do {
                let next = try await Task.detached(priority: .userInitiated) {
                    try library.map(location)
                }.value
                showTexture = false
                map = next
                stage?.install(next)
                player = next.collision.map { TownPlayer(collision: $0) }
                controlling = player != nil
                if controlling { stage?.showPlayer(hero) }
                reset()
            } catch { self.error = error.localizedDescription }
        }
    }

    func reset() {
        if let location = map?.location {
            stopMoving()
            fog = location == .town
            fov = 66
            switch location {
            case .cafe:
                position = [3.4, 1.55, -265.9]
                yaw = 0.08
                pitch = 0.12
            case .town:
                if controlling, let collision = map?.collision {
                    player = TownPlayer(collision: collision)
                    startFollowing()
                    return
                }
                position = [18.7, 1.65, -51.5]
                yaw = 0.42
                pitch = -0.07
            }
            orbit()
            return
        }
        yaw = 2.55
        pitch = 0.045
        zoom = 1
        refreshPose(fit: true)
        orbit()
    }

    func controlHarry(_ enabled: Bool) {
        guard map?.location == .town, enabled != controlling, player != nil else { return }
        stopMoving()
        controlling = enabled
        stage?.showPlayer(enabled ? hero : nil)
        if enabled { startFollowing() }
        else { fov = 66; orbit() }
    }

    private func startFollowing() {
        guard let player, let hero else { return }
        fov = 49
        yaw = player.yaw
        pitch = 0.20
        lookDelay = 0
        trackingHeading = true
        cameraDistance = 3.65
        firstTick = true
        stage?.posePlayer(player, model: hero)
        orbit()
    }

    func look(horizontal: Float, vertical: Float) {
        yaw -= horizontal
        pitch = controlling ? min(1.05, max(-0.15, pitch + vertical)) : min(1.5, max(-1.5, pitch + vertical))
        trackingHeading = false
        lookDelay = 1.3
        orbit()
    }

    private func follow(seconds dt: Float) {
        guard let player, let collision = map?.collision else { return }
        lookDelay = max(0, lookDelay - dt)
        if lookDelay == 0 && (player.speed > 0 || !keys.isDisjoint(with: ["a","d"]) || player.action == .aboutFace) {
            trackingHeading = true
        }
        if trackingHeading {
            let difference = player.yaw - yaw
            yaw += atan2(sin(difference), cos(difference)) * (1 - exp(-9 * dt))
        }
        let target = player.position + SIMD3<Float>(0,1.02,0)
        let limit = collision.boomLength(from: target, yaw: yaw, pitch: pitch, length: 3.65)
        cameraDistance = min(limit, cameraDistance + dt * 5)
        // At a wall, lift the camera above Harry instead of passing through
        // the wall or bringing the camera inside the character mesh.
        let horizontal = cameraDistance * cos(pitch)
        let lift = max(0, 2.85 - cameraDistance)
        let vertical = cameraDistance * sin(pitch) + lift
        position = target + SIMD3(-sin(yaw)*horizontal, vertical, cos(yaw)*horizontal)
        stage?.explore(position: position, yaw: yaw, pitch: atan2(vertical,horizontal), fov: fov, fog: fog)
    }

    func orbit() {
        if controlling { follow(seconds: 0) }
        else if map != nil {
            stage?.explore(position: position, yaw: yaw, pitch: pitch, fov: fov, fog: fog)
        } else {
            stage?.orbit(yaw: yaw, pitch: pitch, zoom: zoom)
        }
    }

    func key(_ key: Character, down: Bool) {
        if down && map != nil && !loading {
            if keys.isEmpty && !controlling { firstTick = true }
            keys.insert(key)
        } else { keys.remove(key) }
    }

    func stopMoving() { keys.removeAll(); running = false }

    private func move(seconds: Double) {
        func axis(_ a: Character, _ b: Character) -> Float {
            (keys.contains(a) ? 1 : 0) - (keys.contains(b) ? 1 : 0)
        }
        let x = axis("d","a"), z = axis("w","s"), y = axis("e","q")
        let speed: Float = map?.location == .town ? 6 : 1.9
        let step = speed * Float(min(0.05, seconds)) / max(1, sqrt(x*x + y*y + z*z))
        position += SIMD3(x*cos(yaw) + z*sin(yaw), y, x*sin(yaw) - z*cos(yaw)) * step
        orbit()
    }

    private func refreshPose(fit: Bool = false, inTick: Bool = false) {
        guard map == nil, let model else { return }
        let sample = cursor.sample(range: clip.range, smooth: smooth, loopBlend: clip.id != "All frames")
        stage?.pose(model, sample: sample, fit: fit, inTick: inTick)
    }

    func tick(seconds: Double) {
        guard playing || controlling || !keys.isEmpty else { return }
        // On-demand mode can leave a stale delta spanning the entire pause.
        if firstTick { firstTick = false; return }
        if controlling, !loading, let hero, let collision = map?.collision, var player {
            player.advance(seconds: seconds, keys: keys, running: running, collision: collision)
            self.player = player
            stage?.posePlayer(player, model: hero)
            follow(seconds: Float(min(0.1, seconds)))
            return
        }
        if map != nil { move(seconds: seconds); return }
        cursor.advance(seconds: seconds, rate: Double(clip.fps) * speed, range: clip.range)
        let changed = frame != cursor.frame
        if changed { frame = cursor.frame }
        if smooth || changed { refreshPose(inTick: true) }
    }

    func seek(_ newFrame: Int) {
        frame = min(clip.range.upperBound, max(clip.range.lowerBound, newFrame))
        cursor = PlaybackCursor(frame: frame)
        refreshPose()
    }

    func step(_ delta: Int) {
        let next = frame + delta
        seek(clip.range.contains(next) ? next : (delta > 0 ? clip.range.lowerBound : clip.range.upperBound))
    }

    func export() {
        playing = false
        guard let stage, let model else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = map.map { $0.location.rawValue + ".png" } ?? "\(model.name)-\(frame).png"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do { try await stage.snapshot(to: url) }
                catch { self.error = error.localizedDescription }
            }
        }
    }
}
