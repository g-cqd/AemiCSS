/// A strongly typed CSS value that serializes canonically into CSS source text.
public protocol CSSValue: Sendable, Hashable {
    /// Canonical CSS text representation.
    var cssText: String { get }
}

/// Deterministic, compact CSS number formatting (strips trailing zeros and leading zero on `(-1, 1)`).
public enum CSSNumberFormat {
    /// Formats `value` up to `maxFractionDigits` decimal places with canonical CSS compaction.
    public static func format(_ value: Double, maxFractionDigits: Int = 4) -> String {
        guard value.isFinite else { return "0" }
        var scale = 1.0
        for _ in 0 ..< max(0, maxFractionDigits) {
            scale *= 10.0
        }
        let rounded = (value * scale).rounded()
        if rounded == 0 { return "0" }
        let negative = rounded < 0
        let absScaled = Int64(abs(rounded))
        let intScale = Int64(scale)
        let whole = absScaled / intScale
        var frac = absScaled % intScale
        if frac == 0 {
            return negative ? "-\(whole)" : "\(whole)"
        }
        var digits = maxFractionDigits
        while digits > 0, frac % 10 == 0 {
            frac /= 10
            digits -= 1
        }
        var fracStr = String(frac)
        while fracStr.count < digits {
            fracStr = "0" + fracStr
        }
        let prefix = negative ? "-" : ""
        if whole == 0 {
            return "\(prefix).\(fracStr)"
        }
        return "\(prefix)\(whole).\(fracStr)"
    }
}
