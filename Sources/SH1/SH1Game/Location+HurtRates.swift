import SH1Assets

extension Location {
    /// How fast Harry sways when something hits him, in keys a second: from the front or behind, and from a side. Rows
    /// 210 to 213 of `harryMapAnimInfos`.
    var hurtRates: SIMD2<Float> {
        if self == .boilerRoom { return [25, 20] }

        return name.chapter == 0 ? [15, 15] : [15, 10]
    }
}
