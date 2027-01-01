import SH1Assets
import simd

/// `g_WeatherParticle_Box` and what each map does with it: the houses, sheds and roofs that no snow or rain falls into.
///
/// Every map has this in its own code, by the room and by where Harry stands. The last walls stay as they are in a
/// room that says nothing.
struct SnowWalls: Equatable, Sendable {
    /// Native Q12 metres. A wall under a roof stands farther back near the ground: it starts this far behind its place
    /// and comes closer by a quarter of the height.
    private static let roofDepth = 0x1400
    /// The native height in metres from which the wall under a roof stands straight.
    private static let eaves = -4.5
    private static let cafeWindows = SnowWall([-0.3, 275], [-0.3, 265])
    private static let garage = SnowWall([-5, 211], [15, 211])
    /// The X that parts the two rooms of MAP0_S02 with windows on one side from the one with windows all around.
    private static let singleWindowX = -120
    /// The rooms of MAP1_S06 that show the courtyard, with the wall between the two. No other room there has snow.
    private static let schoolWindows = [
        9: SnowWall([55, 137], [62, 137]), 12: SnowWall([105.5, 67], [105.5, 50]),
        13: SnowWall([145, 24], [132, 24]), schoolDoor: SnowWall([96.5, 15], [103.5, 15]),
    ]
    private static let schoolDoor = 14
    /// The antique shop of MAP2_S02 and MAP4_S02 has neither a window nor snow or rain.
    private static let antiqueShop = 17
    /// The only room of MAP4_S03 with rain, and the wall of the mall there. The hall behind it is dry.
    private static let mallYard = 20
    private static let mallFront = SnowWall([133, 130], [133, 150])
    /// The rooms of MAP5_S03 with a window. No other room there has snow.
    private static let motelWindows = [
        7: SnowWall([55.5, 63], [55.5, 58]), 8: SnowWall([100, 56.5], [104, 56.5]),
    ]
    /// The snow in ``schoolDoor``, behind the windows of the motel and behind most windows of the hospital has its place
    /// 256 steps of the ordering table farther away, in metres.
    private static let doorDepth: Float = 8

    /// The windows of the hospital by the rooms of MAP3_S00, S01 and S06. No other room there has snow.
    private static let hospitalWindows = [
        3: [SnowWall([101.5, 100], [101.5, 105])],
        hospitalCorner: [SnowWall([17.7, 30], [17.7, 17]), SnowWall([17.5, 15], [15, 15])],
        8: [SnowWall([63.5, 57], [63.5, 63])], 9: [SnowWall([104, 56], [104, 61.5])],
        11: [SnowWall([143.8, 18], [143.8, 22])],
    ]
    /// The room with windows on two sides. Its snow has its usual place in the ordering table.
    private static let hospitalCorner = 5

    /// A flake behind all of them appears in front of the last one.
    private(set) var walls = [SnowWall]()
    /// Whether every wall sends back what is behind it, whatever the others hide.
    private var actsAlone = false
    /// Whether the first wall is one under a roof.
    private var hasRoof = false
    /// Q12, with Y down. No room but one sets it, and it stays from then on.
    private var roofHeight = 0
    /// The walls that the rooms of MAP0_S02 have left behind. At first none of them hides anything.
    private var houseWalls = [SnowWall](repeating: SnowWall(start: .zero, end: .zero), count: 4)
    /// How much farther away than it is the picture sorts the snow, in metres.
    private(set) var setback: Float = 0

    /// Whether a room of the map shows any snow or rain.
    static func open(_ room: Int, of location: Location) -> Bool {
        switch location {
        case _ where location.isHospitalOfFog: hospitalWindows[room] != nil
        case .schoolAfter: schoolWindows[room] != nil
        case .centralTown, .otherTown: room != antiqueShop
        case .mall: room == mallYard
        case .motel: motelWindows[room] != nil
        default: true
        }
    }

    /// Whether a place has a roof although its room shows rain.
    ///
    /// - Parameter harry: In the original's space, Q12.
    static func shelter(_ harry: SIMD3<Int>, in room: Int, of location: Location) -> Bool {
        location == .mall && room == mallYard && mallFront.hides([harry.x, harry.z])
    }

    /// WeatherParticle_SystemUpdate as a room loads.
    mutating func enter(_ room: Int, of location: Location) {
        switch (location, room) {
        case (.cafe, _): set([Self.cafeWindows])
        case (.town, 38):
            set([
                SnowWall([120, 303.5], [110, 303.5]), SnowWall([128.3, 295], [128.3, 305]),
                SnowWall([111.3, 298], [111.3, 295]),
            ])
        case (.town, 23): set([SnowWall([-186, 301], [-188, 301])], hasRoof: true)
        case (.town, 37): set([SnowWall([121, 223], [114, 223]), SnowWall([128.3, 215], [128.3, 220])])
        case (.town, 40): set(Self.box([-48, 349], [-48, 343], [-39, 343], [-39, 349]))
        case (.town, _), (.centralTown, _): set([])
        case (.mall, Self.mallYard): set([Self.mallFront])
        case (.schoolAfter, _):
            guard let window = Self.schoolWindows[room] else { return }

            set([window])
            setback = room == Self.schoolDoor ? Self.doorDepth : 0
        case (.motel, _):
            setback = Self.doorDepth
            if let window = Self.motelWindows[room] { set([window]) }
        case _ where location.isHospitalOfFog:
            let windows = Self.hospitalWindows[room]
            set(windows ?? [])
            setback = windows == nil || room == Self.hospitalCorner ? 0 : Self.doorDepth
            actsAlone = true
        default: break
        }
    }

    /// WeatherParticle_Update
    ///
    /// - Parameter harry: In the original's space, Q12.
    mutating func follow(_ harry: SIMD3<Int>, in room: Int, of location: Location) {
        switch location {
        case .town: followInTown(SIMD2<Double>(Double(harry.x), Double(harry.z)) / 4096, room: room)
        case .townHouses: followInHouses(harry, room: room)
        case .resort: followInResort(SIMD2<Double>(Double(harry.x), Double(harry.z)) / 4096)
        default: break
        }
    }

    /// Where the picture shows a flake. It falls and lands where it is.
    ///
    /// - Parameter height: Q12, with Y down.
    func place(of flake: SIMD2<Int>, height: Int) -> SIMD2<Int> {
        guard var last = walls.last else { return flake }

        if actsAlone { return walls.reduce(flake) { $1.hides($0) ? $1.mirrored($0) : $0 } }
        if hasRoof && height >= roofHeight { last = last.moved(toZ: last.start.y + Self.roofDepth + height >> 2) }
        let isHidden = last.hides(flake) && walls.dropLast().allSatisfy { $0.hides(flake) }
        return isHidden ? last.mirrored(flake) : flake
    }

    /// The walls with the windows of a room of MAP0_S02. Nil for one without windows.
    static func houseWalls(_ room: Int) -> [SnowWall]? {
        switch room {
        case 2: box([-101.5, 23.8], [-101.5, 17], [-98.5, 17], [-98.5, 23.8])
        case 3: [SnowWall([-145, 15.5], [-135, 15.5])]
        case 4: [SnowWall([-184, 23], [-184, 16])]
        default: nil
        }
    }

    // MARK: - Maps

    private mutating func followInTown(_ harry: SIMD2<Double>, room: Int) {
        switch room {
        case 3:
            guard harry.y > 200 else { return set([]) }

            set([Self.garage], hasRoof: true)
            roofHeight = Int(Self.eaves * 4096)
        case 7:
            if Self.contains(harry, x: -55 ... -33, z: -14...0) {
                set([
                    SnowWall([-44.5, -11.2], [-44.5, -13]), SnowWall([-43, -13], [-43, -11.2]),
                    SnowWall([-43, -11.2], [-44.5, -11.2]),
                ])
            } else if Self.contains(harry, x: -90 ... -56, z: -14...0) {
                set([
                    SnowWall([-79, -10.5], [-79, -13]), SnowWall([-66.5, -13], [-66.5, -10.5]),
                    SnowWall([-66.5, -10.5], [-79, -10.5]),
                ])
            } else {
                set([])
            }
        case 1:
            if harry.x > -240, harry.x < -226, harry.y > 136 {
                set([
                    SnowWall([-232, 151], [-229, 151]), SnowWall([-232, 158], [-232, 151]),
                    SnowWall([-228, 151], [-228, 158]),
                ])
            } else if harry.x <= -240, harry.y > 133 {
                set([SnowWall([-251, 142], [-248.2, 142]), SnowWall([-248.2, 142], [-248.2, 147])])
            } else {
                set([])
            }
        case 6:
            guard Self.contains(harry, x: -225 ... -195, z: -100 ... -72) else { return set([]) }

            set([
                SnowWall([-208, -93], [-208, -91]), SnowWall([-212, -91], [-212, -93]),
                SnowWall([-208, -91], [-212, -91]),
            ])
        case 27:
            guard harry.x < -275, harry.y < -175 else { return set([]) }

            set([
                SnowWall([-287, -182.5], [-285.5, -182.5]), SnowWall([-285.5, -177.5], [-287, -177.5]),
                SnowWall([-285.5, -181.5], [-285.5, -178.4]),
            ])
        default: break
        }
    }

    private mutating func followInHouses(_ harry: SIMD3<Int>, room: Int) {
        // A room with windows on one side leaves the other three walls of the first one alone.
        if let walls = Self.houseWalls(room) { houseWalls = walls + houseWalls.dropFirst(walls.count) }

        set(harry.x < Self.singleWindowX * 4096 ? Array(houseWalls.prefix(1)) : houseWalls)
    }

    /// The two roofs of MAP5_S01 over the pavement.
    private mutating func followInResort(_ harry: SIMD2<Double>) {
        if Self.contains(harry, x: 13...44, z: -33 ... -20) {
            set([
                SnowWall([24, -19], [24, -21.5]), SnowWall([31.5, -21.5], [31.5, -19]),
                SnowWall([24, -21.5], [31.5, -21.5]),
            ])
        } else if Self.contains(harry, x: 43...70, z: -82 ... -56) {
            set([
                SnowWall([58.7, -70.5], [58.7, -68]), SnowWall([54.5, -68], [54.5, -70.5]),
                SnowWall([54.5, -70.5], [58.7, -70.5]),
            ])
        } else {
            set([])
        }
    }

    private mutating func set(_ walls: [SnowWall], hasRoof: Bool = false) {
        self.walls = walls
        self.hasRoof = hasRoof
    }

    /// Four corners as the walls of a room: two sides, then the two between them.
    private static func box(
        _ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>
    ) -> [SnowWall] {
        [SnowWall(a, b), SnowWall(c, d), SnowWall(d, a), SnowWall(b, c)]
    }

    /// Without the edges.
    private static func contains(_ point: SIMD2<Double>, x: ClosedRange<Double>, z: ClosedRange<Double>) -> Bool {
        x.lowerBound < point.x && point.x < x.upperBound && z.lowerBound < point.y && point.y < z.upperBound
    }
}
