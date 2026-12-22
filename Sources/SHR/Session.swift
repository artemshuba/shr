import AppKit
import DiscKit
import Observation
import SHRGame
import SHRRendering

/// Owns the disc and the single Atomic stage. Only the active mode receives ticks.
@MainActor @Observable
final class Session {
    enum Content {
        case model(ModelInspector)
        case location(LocationSession)
    }

    private(set) var library: Library?
    private(set) var content: Content?
    private(set) var loading = false
    var error: String?
    private var stage: Stage?
    private var hero: CharacterModel?

    var selectedModel: String? {
        guard case .model(let inspector) = content else { return nil }
        return inspector.model.name
    }

    var selectedLocation: Location? {
        guard case .location(let scene) = content else { return nil }
        return scene.map.location
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.message = "Open Silent Hill (Europe) • SLES-01514 • BIN or BIN.ECM"
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    private func pause() {
        switch content {
        case .model(let inspector): inspector.playing = false
        case .location(let scene): scene.stopMoving()
        case nil: break
        }
    }

    func open(_ url: URL, initial: Location? = nil) {
        guard !loading else { return }
        pause()
        loading = true
        Task {
            do {
                let (disc, hero) = try await Task.detached(priority: .userInitiated) {
                    let disc = try Library(url: url)
                    return (disc, try disc.model("HERO"))
                }.value
                let stage = try self.stage ?? Stage { [weak owner = self] seconds in owner?.tick(seconds: seconds) }
                self.stage = stage
                library = disc
                self.hero = hero
                content = .model(ModelInspector(model: hero, stage: stage))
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
        guard let library, let stage, name != selectedModel, !loading else { return }
        do {
            let model = try library.model(name)
            if case .model(let inspector) = content {
                inspector.install(model)
            } else {
                content = .model(ModelInspector(model: model, stage: stage))
            }
        } catch { self.error = "\(name) · \(error.localizedDescription)" }
    }

    func select(_ location: Location) {
        guard let library, let hero, let stage, location != selectedLocation, !loading else { return }
        pause()
        loading = true
        Task {
            defer { loading = false }
            do {
                let world = try await Task.detached(priority: .userInitiated) {
                    World(map: try library.map(location))
                }.value
                content = .location(LocationSession(world: world, hero: hero, stage: stage))
            } catch { self.error = error.localizedDescription }
        }
    }

    private func tick(seconds: Double) {
        guard !loading else { return }
        switch content {
        case .location(let scene): scene.tick(seconds: seconds)
        case .model(let inspector): inspector.tick(seconds: seconds)
        case nil: break
        }
    }

    func export() {
        guard let stage, !loading else { return }
        pause()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        switch content {
        case .location(let scene): panel.nameFieldStringValue = scene.map.location.rawValue + ".png"
        case .model(let inspector): panel.nameFieldStringValue = "\(inspector.model.name)-\(inspector.frame).png"
        case nil: return
        }
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do { try await stage.snapshot(to: url) }
                catch { self.error = error.localizedDescription }
            }
        }
    }
}
