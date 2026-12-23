import AtomicBase
import Foundation

/// The mods of the street and what they have added to the current location.
@MainActor struct StreetMods {
    enum ModError: LocalizedError {
        case unavailable
        /// Two mods share a title.
        case duplicateTitle(String)
        /// Two mods draw over the surfaces, which have room for one layer.
        case crowdedSurface([String])

        var errorDescription: String? {
            switch self {
            case .unavailable: "This mod is not available here."
            case .duplicateTitle(let title): "Two mods are called “\(title)”."
            case .crowdedSurface(let titles):
                "Only one mod can draw over the street. Enabled: \(titles.joined(separator: ", "))."
            }
        }
    }

    let titles: [String]
    /// Part of the street's shaders.
    let layer: SurfaceLayer?
    private let mods: [any StreetMod]
    /// By title. Kept while an option is off, since building one can take a moment.
    private var additions = [String: StreetAddition]()
    private var shown = Set<String>()
    private var withShaders = Set<String>()

    var materials: [ShaderMaterial] { additions.values.flatMap(\.materials) }
    /// The sky of the mods that are on.
    var sky: StreetSky? { titles.lazy.filter(shown.contains).compactMap { additions[$0]?.sky }.first }

    init(_ mods: [any StreetMod]) throws {
        self.mods = mods
        titles = mods.map(\.title)
        for title in titles where titles.count(where: { $0 == title }) > 1 { throw ModError.duplicateTitle(title) }

        let layers = try mods.compactMap { mod in try mod.surfaceLayer().map { (mod.title, $0) } }
        guard layers.count <= 1 else { throw ModError.crowdedSurface(layers.map(\.0)) }
        layer = layers.first?.1
    }

    func needsEnhancedLighting(_ title: String) -> Bool {
        mods.contains { $0.title == title && $0.needsEnhancedLighting }
    }

    func isShown(_ title: String) -> Bool { shown.contains(title) }

    func setFog(_ enabled: Bool) {
        for addition in additions.values { addition.setFog(enabled) }
    }

    /// Adds the objects of a mod to the scene.
    mutating func show(_ title: String, in street: StreetScene, under parent: Node) throws -> StreetAddition {
        guard let mod = mods.first(where: { $0.title == title }) else { throw ModError.unavailable }

        if !withShaders.contains(title) {
            try mod.registerShaders(on: street.renderer)
            withShaders.insert(title)
        }
        let addition = try additions[title] ?? mod.addition(to: street)
        additions[title] = addition
        if let node = addition.node { parent.addChild(node) }
        shown.insert(title)
        return addition
    }

    mutating func hide(_ title: String) -> StreetAddition? {
        additions[title]?.node?.removeFromParent()
        shown.remove(title)
        return additions[title]
    }

    /// Forgets the location.
    mutating func clear() {
        additions.removeAll()
        shown.removeAll()
    }
}
