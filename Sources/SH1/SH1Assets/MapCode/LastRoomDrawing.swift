/// The functions of MAP7_S03 that only draw, by their addresses on the European disc. SHR does not run them: it reads
/// what they would draw, see ``LastRoomReader``.
enum LastRoomDrawing: UInt32, CaseIterable {
    /// A picture that lies flat on the screen.
    case picture = 0x800d_a604  // func_800D8954
    /// A picture that stands upright and leans to its way.
    case leaningPicture = 0x800d_aa40  // func_800D8D90
    /// A flame on a bone.
    case boneFlame = 0x800d_ca98  // func_800DADE0
    /// The grid of the embers.
    case embers = 0x800d_9494  // func_800D77E4
    /// The grid of the light that goes from Dahlia to Cybil.
    case beam = 0x800d_7f0c  // func_800D625C
    /// The grid of what splashes out of the bottle.
    case splash = 0x800d_88bc  // func_800D6C0C
    case star = 0x800d_a508  // func_800D8858
    /// One half of the light around the boss.
    case halo = 0x800e_415c  // func_800E24A0
    /// What follows the drawing of all bolts at the end of func_800DC544. It only counts time.
    case boltsEnd = 0x800d_d858  // func_800DBBA0
    case snow = 0x800c_ee20  // WeatherParticle_SystemUpdate

    /// The function that leaves the last picture in the new one draws with it, and nothing else in the map does.
    static let trail = SharedFunction.drawMode

    /// What is left of the code of the map without them. A call to one of them leaves it then.
    static func cut(from range: Range<UInt32>) -> [Range<UInt32>] {
        var rest = [Range<UInt32>](), start = range.lowerBound
        for entry in allCases.map(\.rawValue).sorted() {
            rest.append(start..<entry)
            start = entry + 4
        }
        return rest + [start..<range.upperBound]
    }
}
