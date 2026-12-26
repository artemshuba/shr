import Testing
@testable import SH1Assets

@Suite struct LastRoomDrawingTests {
    /// The machine may not run the first instruction of a function that SHR draws in its place, and only that one.
    @Test func eachFunctionIsCutOutOfTheCode() {
        let code: Range<UInt32> = 0x800c_b370..<0x800f_6c70
        let entries = LastRoomDrawing.allCases.map(\.rawValue), parts = MapCode.cut(entries, from: code)
        #expect(entries.allSatisfy { entry in !parts.contains { $0.contains(entry) } })
        #expect(entries.allSatisfy { entry in parts.contains { $0.contains(entry + 4) } })
        #expect(parts.reduce(0) { $0 + $1.count } == code.count - 4 * entries.count)
        #expect(parts.first?.lowerBound == code.lowerBound && parts.last?.upperBound == code.upperBound)
    }

    /// The first picture of the function covers the new one, and those after it mix with it.
    @Test func theLastPictureStandsStillOnce() {
        var last: Afterimage?, names = [String]()
        // The light on Cybil, a picture without anything, and then the function.
        let pictures = [(false, false), (false, true), (false, false), (true, false), (true, false), (true, false)]
        for (isLeft, isNear) in pictures {
            last = Afterimage(after: last, isLeft: isLeft, isNear: isNear)
            names.append(last.map { "\($0)" } ?? "nothing")
        }
        #expect(names == ["nothing", "records", "records", "holds", "blends", "blends"])
        #expect(Afterimage(after: .blends, isLeft: false, isNear: false) == nil)
    }

    /// The scene in the hidden room of MAP7_S02 keeps one picture and later lets the new ones shine through it.
    @Test func aKeptPictureDissolves() {
        var last: Afterimage?
        last = Afterimage(after: last, isLeft: false, isNear: true, isKept: true)
        #expect(last == .keeps)
        last = Afterimage(after: last, isLeft: true, isNear: true)
        #expect(last == .holds)
        for look in [Afterimage.dissolves(1), .dissolves(0.5), .fades] {
            last = Afterimage(after: last, isLeft: true, isNear: true, look: look)
            #expect(last == look)
        }
        last = Afterimage(after: last, isLeft: true, isNear: true)
        #expect(last == .blends)
    }
}
