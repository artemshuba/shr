import Foundation

/// The texts of the disc have one byte for each letter. The letters with accents are those of Latin-1.
extension String {
    /// - Parameter bytes: The text without the zero at its end.
    package init(consoleBytes bytes: some Sequence<UInt8>) {
        var scalars = UnicodeScalarView()
        for byte in bytes { scalars.append(Unicode.Scalar(byte)) }
        self.init(scalars)
    }

    /// The text as the console has it. A letter that it does not know becomes another one.
    package var consoleBytes: some Collection<UInt8> {
        unicodeScalars.lazy.map { UInt8(truncatingIfNeeded: $0.value) }
    }
}
