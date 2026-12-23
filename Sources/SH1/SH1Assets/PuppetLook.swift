/// Which head and which clothes a puppet wears.
package struct PuppetLook: Hashable, Sendable {
    /// WorldGfx_CharaMeshSwap. Both models hold three heads of two objects each and show one.
    private static let heads: [Set<Int>] = [[2, 5], [3, 6], [4, 7]]
    /// Every look moves the CLUT row of the whole model by this much.
    private static let paletteRows = 16

    /// 0 through 2.
    package let head, palette: Int

    package init(head: Int, palette: Int) {
        self.head = head
        self.palette = palette
    }

    /// Objects of the ILM that this look hides.
    var hidden: Set<Int> {
        Self.heads.enumerated().reduce(into: []) { if $1.offset != head { $0.formUnion($1.element) } }
    }

    var paletteOffset: Int { palette * Self.paletteRows }

    /// The renderer tells meshes apart by name.
    func name(of model: String) -> String { "\(model)-\(head + 1)\(palette + 1)" }
}
