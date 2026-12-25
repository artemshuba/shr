import AtomicBase
import Foundation
import SH1Assets
import SH1Game

/// The mods of the street and what they have added to the current location.
@MainActor struct StreetMods {
    enum ModError: LocalizedError {
        case unavailable
        /// Two mods share a title.
        case duplicateTitle(String)
        /// Two mods draw over the surfaces, which have room for one layer.
        case crowdedSurface([String])
        /// Two mods have a shader for the looks of surfaces, which has room for one.
        case crowdedDetail([String])

        var errorDescription: String? {
            switch self {
            case .unavailable: "This mod is not available here."
            case .duplicateTitle(let title): "Two mods are called “\(title)”."
            case .crowdedSurface(let titles):
                "Only one mod can draw over the street. Enabled: \(titles.joined(separator: ", "))."
            case .crowdedDetail(let titles):
                "Only one mod can change the look of the street. Enabled: \(titles.joined(separator: ", "))."
            }
        }
    }

    let titles: [String]
    /// Part of the street's shaders.
    let shaders: SurfaceShaders
    private let mods: [any StreetMod]
    /// By title. Kept while an option is off, since building one can take a moment. Those with an update can start anew.
    private var additions = [String: StreetAddition]()
    private var shown = Set<String>()
    private var withShaders = Set<String>()
    /// What ``playerStyle(for:)`` has made. The outer `nil` asks for it again.
    private var madeStyle: (any PoseStyle)??
    /// The wind of the last frame.
    private(set) var wind: AirFlow?

    var materials: [ShaderMaterial] { additions.values.flatMap(\.materials) }
    var fogMaterials: [ShaderMaterial] { additions.values.flatMap(\.fogMaterials) }
    /// The sky of the mods that are on.
    var sky: StreetSky? { titles.lazy.filter(shown.contains).compactMap { additions[$0]?.sky }.first }

    init(_ mods: [any StreetMod]) throws {
        self.mods = mods
        titles = mods.map(\.title)
        for title in titles where titles.count(where: { $0 == title }) > 1 { throw ModError.duplicateTitle(title) }

        let layers = try mods.compactMap { mod in try mod.surfaceLayer().map { (mod.title, $0) } }
        guard layers.count <= 1 else { throw ModError.crowdedSurface(layers.map(\.0)) }

        let details = try mods.compactMap { mod in try mod.surfaceDetail().map { (mod.title, $0) } }
        guard details.count <= 1 else { throw ModError.crowdedDetail(details.map(\.0)) }

        shaders = SurfaceShaders(detail: details.first?.1, layer: layers.first?.1)
    }

    private var makePlayerStyle: ((CharacterModel) -> (any PoseStyle)?)? {
        titles.lazy.filter(shown.contains).compactMap { additions[$0]?.playerStyle }.first
    }
    /// Whether a mod that is on draws the flash and the smoke of the weapons.
    var replacesGunfire: Bool { shown.contains { additions[$0]?.replacesGunfire == true } }
    /// Whether a mod that is on draws the spray of a hit.
    var replacesSpray: Bool { shown.contains { additions[$0]?.replacesSpray == true } }

    /// The switches of a location.
    /// - Parameter combat: Whether Harry can fight there.
    func titles(in location: Location, combat: Bool) -> [String] {
        mods.filter { $0.hasSwitch && (combat || !$0.needsCombat) && $0.locations.contains(location) }.map(\.title)
    }

    func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] {
        mods.filter { $0.locations.contains(map.location) }.flatMap { $0.surfaces(of: map, pictures: directory) }
    }

    func needsEnhancedLighting(_ title: String) -> Bool {
        mods.contains { $0.title == title && $0.needsEnhancedLighting }
    }

    /// Whether a mod that is on draws over the surfaces.
    var hasLayer: Bool { shown.contains { additions[$0]?.layer != nil } }

    func isShown(_ title: String) -> Bool { shown.contains(title) }

    func setFog(_ enabled: Bool) {
        for addition in additions.values { addition.setFog(enabled) }
    }

    /// Asks for the wind, then runs the updates of the mods that are on, in the order of the list.
    mutating func update(_ frame: StreetFrame) {
        var frame = frame
        wind = titles.filter(shown.contains).compactMap { additions[$0]?.wind }.first.map { $0(frame) }
        frame.wind = wind
        for title in titles where shown.contains(title) { additions[title]?.update?(frame) }
    }

    /// How the mods that are on draw Harry's clips. It is made once, until another mod is shown or hidden.
    mutating func playerStyle(for hero: CharacterModel) -> (any PoseStyle)? {
        if let madeStyle { return madeStyle }

        let style = makePlayerStyle?(hero)
        madeStyle = .some(style)
        return style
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
        madeStyle = nil
        return addition
    }

    mutating func hide(_ title: String) -> StreetAddition? {
        let addition = additions[title]
        addition?.node?.removeFromParent()
        shown.remove(title)
        madeStyle = nil
        if let addition, addition.update != nil, addition.startsAnew { additions[title] = nil }
        return addition
    }

    /// Forgets the location.
    mutating func clear() {
        additions.removeAll()
        shown.removeAll()
        madeStyle = nil
        wind = nil
    }
}
