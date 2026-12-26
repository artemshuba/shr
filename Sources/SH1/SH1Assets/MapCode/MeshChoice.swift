/// The parts of a character that take turns, such as its hands with and without a thing: WorldGfx_CharaMeshSwap.
struct MeshChoice: Sendable {
    /// Parts of which a number brings some and hides the others. Zero changes nothing.
    private struct Group {
        let parts: Set<Int>
        let choices: [Set<Int>]
    }

    /// The bits of a call for each group.
    private static let bits = 4

    /// By their places in the model. All of them show until the first call.
    private(set) var shown: Set<Int>
    private let character: Int

    /// - Parameter character: `e_CharaId`
    /// - Returns: Nil for a character without such parts.
    init?(character: Int) {
        let groups = Self.groups(of: character)
        guard !groups.isEmpty else { return nil }

        self.character = character
        shown = groups.reduce(into: []) { $0.formUnion($1.parts) }
    }

    mutating func change(_ call: Int) {
        for (index, group) in Self.groups(of: character).enumerated() {
            let number = call >> (Self.bits * index) & (1 << Self.bits - 1)
            guard group.choices.indices.contains(number - 1) else { continue }

            shown.subtract(group.parts)
            shown.formUnion(group.choices[number - 1])
        }
    }

    private static func groups(of character: Int) -> [Group] {
        switch character {
        // Cybil under the parasite. The second part of the first group is her hand with the pistol.
        case 24:
            [
                Group(parts: [2, 3], choices: [[2], [3]]),
                Group(parts: [0, 1], choices: [[0], [0, 1]]),
            ]
        // Cybil and Cybil of the endings.
        case 26, 27:
            [
                Group(parts: [20, 21], choices: [[20], [20, 21]]),
                Group(parts: [18, 19], choices: [[18], [18, 19]]),
            ]
        // Dahlia and Dahlia of the endings.
        case 30, 31: [Group(parts: [0, 1, 2, 3], choices: [[0], [1, 2], [3]])]
        // Kaufmann and Kaufmann of the endings.
        case 38, 39:
            [
                Group(parts: [3, 4, 5, 6], choices: [[3], [4], [4, 5], [3, 6]]),
                Group(parts: [0, 1, 2], choices: [[0], [1], [1, 2]]),
            ]
        default: []
        }
    }
}
