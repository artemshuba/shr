import Foundation

/// The text of a map message without the codes in it, Gfx_MapMsg_StringDraw.
struct MarkedText {
    enum Code: Equatable {
        /// `E`: no page follows.
        case end
        /// `S`: the kind of the question that the page asks.
        case question(Int)
        /// `J`: seconds until the page turns on its own.
        case timer(Double)
        /// `M`: every line stands in the middle.
        case middle
        /// `H`: text of half the height.
        case halfHeight
        /// `L`: the place on the screen.
        case line(Int)
        /// `D`: the whole page shows at once.
        case all
    }

    let text: String
    /// One for every character of the text.
    let colors: [TextColor]
    let codes: [Code]

    init(_ raw: String) throws {
        var rest = raw.replacingOccurrences(of: "\t", with: "")[...]
        var text = "", colors = [TextColor](), codes = [Code](), color = TextColor.white
        while let character = rest.popFirst() {
            guard character == "{" else {
                text.append(character)
                colors.append(color)
                continue
            }
            guard let end = rest.firstIndex(of: "}") else { throw FormatError("Unterminated code in a message.") }

            let code = rest[..<end]
            rest = rest[rest.index(after: end)...]
            if code.first == "C" {
                guard let next = Int(code.dropFirst()).flatMap(TextColor.init) else {
                    throw FormatError("Unknown text color.")
                }
                color = next
            } else {
                codes.append(try Self.code(code))
            }
        }

        self.text = text
        self.colors = colors
        self.codes = codes
    }

    private static func code(_ text: Substring) throws -> Code {
        let number = Int(text.dropFirst())
        switch (text.first, number) {
        case ("E", nil): return .end
        case ("M", nil): return .middle
        case ("H", nil): return .halfHeight
        case ("D", nil): return .all
        case ("S", let kind?): return .question(kind)
        case ("L", let line?): return .line(line)
        case ("J", nil):
            // Such as J1(1.5). The digit tells whether a voice belongs to the page.
            guard let open = text.firstIndex(of: "("), text.last == ")",
                let seconds = Double(text[text.index(after: open)...].dropLast())
            else { break }

            return .timer(seconds)
        default: break
        }
        throw FormatError("Unsupported control code {\(text)}.")
    }
}
