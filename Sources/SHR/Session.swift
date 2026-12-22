import AppKit
import SH1Assets
import Observation
import SH1Game
import SH1Rendering

/// Keep the same runtime when a new disc or location is loaded.
@MainActor @Observable
final class Session {
    private var library: Library?
    private(set) var game: LocationSession?
    private(set) var loading = false
    var error: String?
    var showFPS = false
    private var stage: Stage?
    private var hero: CharacterModel?

    func choose() {
        let panel = NSOpenPanel()
        panel.message = "Open Silent Hill (Europe) • SLES-01514 • BIN or BIN.ECM"
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ url: URL, initial: Location = .opening) {
        guard !loading else { return }
        game?.stopMoving()
        loading = true
        Task {
            do {
                let (disc, hero, world) = try await Task.detached(priority: .userInitiated) {
                    let disc = try Library(url: url)
                    return (disc, try disc.model("HERO"), World(map: try disc.map(initial)))
                }.value
                let stage = try self.stage ?? Stage { [weak owner = self] seconds in owner?.tick(seconds: seconds) }
                self.stage = stage
                library = disc
                self.hero = hero
                game = LocationSession(world: world, hero: hero, stage: stage)
                UserDefaults.standard.set(url.path, forKey: "lastDisc")
                loading = false
            } catch {
                loading = false
                self.error = error.localizedDescription
            }
        }
    }

    func select(_ location: Location) {
        guard let library, let hero, let stage, location != game?.map.location, !loading else { return }
        game?.stopMoving()
        loading = true
        Task {
            defer { loading = false }
            do {
                let world = try await Task.detached(priority: .userInitiated) {
                    World(map: try library.map(location))
                }.value
                game = LocationSession(world: world, hero: hero, stage: stage)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func tick(seconds: Double) {
        guard !loading else { return }
        game?.tick(seconds: seconds)
    }

    func export() {
        guard let stage, let game, !loading else { return }
        game.stopMoving()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = game.map.location.rawValue + ".png"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do { try await stage.output.snapshot(to: url) }
                catch { self.error = error.localizedDescription }
            }
        }
    }
}
