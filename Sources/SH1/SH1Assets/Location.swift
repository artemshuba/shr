/// A place of the game: one of its 43 maps.
public struct Location: Hashable, Sendable {
    /// The map of the original that the location comes from.
    package let name: MapName

    package init(_ name: MapName) { self.name = name }
}

extension Location {
    public static let opening = Self(MapName(0, 0))
    public static let cafe = Self(MapName(0, 1))
    /// The insides of a few houses of the old town.
    public static let townHouses = Self(MapName(0, 2))
    /// The arena of the Split Head, under the school of the nightmare. Only Combat Test goes there.
    public static let boilerRoom = Self(MapName(1, 5))
    public static let town = Self(MapName(2, 0))
    /// The nightmare of the shopping center. The hall of the Twinfeeler in it is an arena of Combat Test.
    public static let mall = Self(MapName(4, 3))
    /// The roof over the shopping center, the arena of the Floatstinger. Its story leads there as well.
    public static let roof = Self(MapName(4, 5))
    /// The merry-go-round of the amusement park, where Cybil waits under the parasite. The arena of Combat Test is the
    /// tent around it.
    public static let carousel = Self(MapName(6, 4))
    /// The last room of the game, where the Incubator waits.
    public static let nowhere = Self(MapName(7, 3))

    /// Every map that the game goes to, in the order of the story.
    public static let all = MapName.all.filter { !$0.isBlank }.map(Self.init)
    /// The places whose story has a port of its own, and the town. ``MapCode`` reads the others from the disc.
    public static let places: [Self] = [.opening, .cafe, .town]

    /// All the other maps, by the number that their files begin with.
    public static var chapters: [[Self]] {
        let others = all.filter { !places.contains($0) }
        return Set(others.map(\.chapter)).sorted().map { chapter in others.filter { $0.chapter == chapter } }
    }

    public var chapter: Int { name.chapter }

    /// - Parameter code: The two numbers of a map, such as `1_02`.
    public init?(code: String) {
        let numbers = code.split(separator: "_").compactMap { Int($0) }
        guard numbers.count == 2, let location = Self.all.first(where: { $0.name == MapName(numbers[0], numbers[1]) })
        else { return nil }

        self = location
    }

    public var title: String {
        switch self {
        case .opening: "Crash site"
        case .cafe: "Café 5to2"
        case .town: "Old Silent Hill"
        case .boilerRoom: "Boiler room"
        case .mall: "Shopping center"
        case .roof: "Roof of the shopping center"
        case .carousel: "Merry-go-round"
        case .nowhere: "Nowhere"
        default: "Map \(name.chapter)-\(name.section)"
        }
    }

    /// Whether Combat Test has a fight here, in a place with no sky and no fog. See ``MapScene/isArena``.
    package var isArena: Bool { self == .boilerRoom || self == .nowhere || isDark }
    /// Whether nothing but Harry's flashlight lights the arena: presets 6 and 3 of WORLD_ENV_PRESETS.
    package var isDark: Bool { self == .mall || self == .roof || self == .carousel }
    /// `g_ActiveCollisionTriggers` during the fight, the parts of the collision that are there. Bit 0 is the map
    /// itself. Bit 1 in the mall is the wall that breaks after the fight. Bit 2 on the roof is the stairs that have
    /// fallen down when the fight begins. Bit 1 at the merry-go-round is the entrance, which has closed behind Harry.
    package var arenaSurfaces: Int {
        switch self {
        case .mall, .carousel: 0b011
        case .roof: 0b101
        default: 0b001
        }
    }

    /// Whether the story of the map is written out in SHR. See ``MapStory`` for the others.
    package var hasOwnStory: Bool { self == .opening || self == .cafe }
    /// Whether the map lies in the streets of the town. Its header does not tell: the café has the light, the fog and
    /// the snow of the streets around it.
    package var isOutdoors: Bool { self == .opening || self == .town }

    /// Whether SHR has the snow and the rain of the map. Each map has code of its own that keeps them out of its houses.
    package var hasWeather: Bool { Self.places.contains(self) || self == .townHouses }

    /// The map that a door leads to, by its number in the event rows. Nil for one that the game does not have.
    package init?(mapID: Int) {
        guard MapName.all.indices.contains(mapID) else { return nil }

        self.init(MapName.all[mapID])
    }

    /// The sectors that a location with a story of its own or a fight needs. Nil for all the sectors of the area.
    ///
    /// - Parameter withStory: Harry can walk through the whole mall in the story, and fights in one hall of it.
    func files(withStory: Bool) -> [String]? {
        switch self {
        case .opening:
            [
                "FE01", "FE02", "FE03", "FF02", "FF03", "FF04", "FF05",
                "0002", "0003", "0004", "0005",
                // The alley behind the gate, stored as three separate rooms.
                "FD05", "FD06", "FB05", "F905", "F906",
            ].map { "THR" + $0 }
        case .cafe: ["THR0006", "THRFF06"]
        case .boilerRoom: ["SU00FF"]
        // The hall goes over the border of two sectors. The map has none next to them.
        case .mall: withStory ? nil : ["SPU0203", "SPU0303"]
        // The two halves of the roof.
        case .roof: withStory ? nil : ["SPUFC02", "SPUFD02"]
        case .carousel: withStory ? nil : ["APU0002"]
        // The room of the fight. The others belong to the endings.
        case .nowhere: withStory ? nil : ["ER03FD"]
        default: nil
        }
    }
}
