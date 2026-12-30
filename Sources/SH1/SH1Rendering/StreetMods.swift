import AtomicBase
import Foundation
import SH1Assets
import SH1Game

/// The mods of the street and what they have added to the current location.
@MainActor struct StreetMods {
    enum ModError: LocalizedError {
        case unavailable
        /// Two mods share an identifier.
        case duplicateID(String)
        /// Two mods draw over the surfaces, which have room for one layer.
        case crowdedSurface([String])
        /// Two mods have a shader for the looks of surfaces, which has room for one.
        case crowdedDetail([String])

        var errorDescription: String? {
            switch self {
            case .unavailable: "This mod is not available here."
            case .duplicateID(let id): "Two mods are called “\(id)”."
            case .crowdedSurface(let titles):
                "Only one mod can draw over the street. Enabled: \(titles.joined(separator: ", "))."
            case .crowdedDetail(let titles):
                "Only one mod can change the look of the street. Enabled: \(titles.joined(separator: ", "))."
            }
        }
    }

    /// In the order of the list.
    private let ids: [String]
    /// Part of the street's shaders.
    let shaders: SurfaceShaders
    private let mods: [any StreetMod]
    /// By the identifier of the mod. Kept while an option is off, since building one can take a moment. Those with an
    /// update can start anew.
    private var additions = [String: StreetAddition]()
    private var shown = Set<String>()
    private var withShaders = Set<String>()
    /// What ``playerStyle(for:)`` has made. The outer `nil` asks for it again.
    private var madeStyle: (any PoseStyle)??
    /// The mods with a switch, by the names of their surfaces.
    private var surfaceMods = [String: String]()
    /// The wind of the last frame.
    private(set) var wind: AirFlow?

    var materials: [ShaderMaterial] { additions.values.flatMap(\.materials) }
    var fogMaterials: [ShaderMaterial] { additions.values.flatMap(\.fogMaterials) }
    /// The sky of the mods that are on.
    var sky: StreetSky? { ids.lazy.filter(shown.contains).compactMap { additions[$0]?.sky }.first }

    /// The tree crowns of the mods that are on.
    var foliageTexture: TextureAsset? {
        ids.lazy.filter(shown.contains).compactMap { additions[$0]?.foliageTexture }.first
    }

    init(_ mods: [any StreetMod]) throws {
        self.mods = mods
        ids = mods.map(\.id)
        for id in ids where ids.count(where: { $0 == id }) > 1 { throw ModError.duplicateID(id) }

        let layers = try mods.compactMap { mod in try mod.surfaceLayer().map { (mod.title, $0) } }
        guard layers.count <= 1 else { throw ModError.crowdedSurface(layers.map(\.0)) }

        let details = try mods.compactMap { mod in try mod.surfaceDetail().map { (mod.title, $0) } }
        guard details.count <= 1 else { throw ModError.crowdedDetail(details.map(\.0)) }

        shaders = SurfaceShaders(detail: details.first?.1, layer: layers.first?.1)
    }

    private var makePlayerStyle: ((CharacterModel) -> (any PoseStyle)?)? {
        ids.lazy.filter(shown.contains).compactMap { additions[$0]?.playerStyle }.first
    }
    /// Whether a mod that is on draws the flash and the smoke of the weapons.
    var replacesGunfire: Bool { shown.contains { additions[$0]?.replacesGunfire == true } }
    /// Whether a mod that is on draws the spray of a hit.
    var replacesSpray: Bool { shown.contains { additions[$0]?.replacesSpray == true } }

    /// The switches of a location.
    /// - Parameter combat: Whether Harry can fight there.
    func ids(in location: Location, combat: Bool) -> [String] {
        mods.filter { $0.hasSwitch && (combat || !$0.needsCombat) && $0.locations.contains(location) }.map(\.id)
    }

    /// The mod with the switch for a surface that ``surfaces(of:pictures:)`` has returned last. Nil for a surface that
    /// follows none.
    func switchID(of surface: String) -> String? { surfaceMods[surface] }

    /// Whether a mod that is on draws over the surfaces.
    var hasLayer: Bool { shown.contains { additions[$0]?.layer != nil } }

    func isShown(_ id: String) -> Bool { shown.contains(id) }

    func setFog(_ enabled: Bool) {
        for addition in additions.values { addition.setFog(enabled) }
    }

    /// Asks for the wind, then runs the updates of the mods that are on, in the order of the list.
    mutating func update(_ frame: StreetFrame) {
        var frame = frame
        wind = ids.filter(shown.contains).compactMap { additions[$0]?.wind }.first.map { $0(frame) }
        frame.wind = wind
        for id in ids where shown.contains(id) { additions[id]?.update?(frame) }
    }

    /// How the mods that are on draw Harry's clips. It is made once, until another mod is shown or hidden.
    mutating func playerStyle(for hero: CharacterModel) -> (any PoseStyle)? {
        if let madeStyle { return madeStyle }

        let style = makePlayerStyle?(hero)
        madeStyle = .some(style)
        return style
    }

    mutating func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] {
        mods.filter { $0.locations.contains(map.location) }.flatMap { mod in
            let surfaces = mod.surfaces(of: map, pictures: directory)
            if mod.hasSwitch { for surface in surfaces { surfaceMods[surface.name] = mod.id } }
            return surfaces
        }
    }

    /// Adds the objects of a mod to the scene.
    mutating func show(_ id: String, in street: StreetScene, under parent: Node) throws -> StreetAddition {
        guard let mod = mods.first(where: { $0.id == id }) else { throw ModError.unavailable }

        if !withShaders.contains(id) {
            try mod.registerShaders(on: street.renderer)
            withShaders.insert(id)
        }
        let addition = try additions[id] ?? mod.addition(to: street)
        additions[id] = addition
        if let node = addition.node { parent.addChild(node) }
        shown.insert(id)
        madeStyle = nil
        return addition
    }

    mutating func hide(_ id: String) -> StreetAddition? {
        let addition = additions[id]
        addition?.node?.removeFromParent()
        shown.remove(id)
        madeStyle = nil
        if let addition, addition.update != nil, addition.startsAnew { additions[id] = nil }
        return addition
    }

    /// Forgets the location.
    mutating func clear() {
        additions.removeAll()
        shown.removeAll()
        surfaceMods.removeAll()
        madeStyle = nil
        wind = nil
    }
}
