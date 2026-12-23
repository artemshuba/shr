import AppKit
import SH1Assets
import Observation
import SH1Game
import SH1Rendering

/// Keep the same runtime when a new disc or location is loaded.
@MainActor @Observable
final class Session {
    /// Why the game is held. It runs only while no reason remains.
    private enum Suspension {
        case inactive, panel
    }

    private var library: Library?
    private(set) var game: LocationSession?
    private(set) var loading = false
    var error: String?
    var showFPS = false
    private var stage: Stage?
    private var hero: CharacterModel?
    @ObservationIgnored private var suspensions = Set<Suspension>() {
        didSet { game?.isPaused = !suspensions.isEmpty }
    }

    /// Pauses the game while its window is not in front.
    func setActive(_ active: Bool) {
        if active { suspensions.remove(.inactive) } else { suspensions.insert(.inactive) }
    }

    func choose() {
        suspensions.insert(.panel)
        defer { suspensions.remove(.panel) }

        let panel = NSOpenPanel()
        panel.message = "Open Silent Hill (Europe) • SLES-01514 • BIN or BIN.ECM"
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ url: URL, initial: Location = .opening, combat: Bool = false) {
        guard !loading else { return }
        game?.stopMoving()
        loading = true
        Task {
            do {
                let (disc, hero, world) = try await Task.detached(priority: .userInitiated) {
                    let disc = try Library(url: url)
                    return (disc, try disc.model("HERO"), try Self.load(disc, initial, combat: combat))
                }.value
                let stage = try self.stage ?? Stage { [weak owner = self] seconds in owner?.tick(seconds: seconds) }
                self.stage = stage
                library = disc
                self.hero = hero
                play(world, hero: hero, stage: stage)
                UserDefaults.standard.set(url.path, forKey: "lastDisc")
                loading = false
            } catch {
                loading = false
                self.error = error.localizedDescription
            }
        }
    }

    private nonisolated static func load(_ disc: Library, _ location: Location, combat: Bool) throws -> World {
        let practice = location == .opening && combat
        return try World(
            map: disc.map(location, loadStory: !practice),
            combatAssets: practice ? CombatAssets(disc) : nil)
    }

    func select(_ location: Location, combat: Bool = false) {
        guard let library, let hero, let stage, !loading,
            location != game?.map.location || combat != (game?.combatStatus != nil)
        else { return }
        game?.stopMoving()
        loading = true
        Task {
            defer { loading = false }
            do {
                let world = try await Task.detached(priority: .userInitiated) {
                    try Self.load(library, location, combat: combat)
                }.value
                play(world, hero: hero, stage: stage)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func play(_ world: World, hero: CharacterModel, stage: Stage) {
        game = LocationSession(world: world, hero: hero, stage: stage) { [weak self] failure in
            self?.error = failure.localizedDescription
        }
        game?.isPaused = !suspensions.isEmpty
        do { try game?.restorePreset() } catch { self.error = error.localizedDescription }
    }

    private func tick(seconds: Double) {
        guard !loading else { return }
        game?.tick(seconds: seconds)
    }

    /// Saves the frame shown when the command was chosen, however long the panel stays open.
    func export() {
        guard let stage, let game, !loading else { return }

        // Holds the frame until it is rendered, then keeps the game waiting for the panel.
        suspensions.insert(.panel)
        let name = game.map.location.rawValue + ".png"
        Task {
            defer { suspensions.remove(.panel) }
            do {
                let png = try await stage.output.snapshot()
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.png]
                panel.nameFieldStringValue = name
                if panel.runModal() == .OK, let url = panel.url { try png.write(to: url) }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
