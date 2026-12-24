/// The digest that the reference runs of the original code print.
enum ReferenceDigest {
    /// FNV-1a over 32-bit values, with a start of its own.
    static func of(_ values: some Sequence<Int>) -> UInt64 {
        values.reduce(1_469_598_103_934_665_603) { hash, value in
            (hash ^ UInt64(UInt32(truncatingIfNeeded: value))) &* 1_099_511_628_211
        }
    }
}
