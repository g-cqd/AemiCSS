/// Supported CSS length & grid track units.
public enum CSSLengthUnit: String, Sendable, Hashable {
    case px, rem, em, ch, ex, vw, vh, dvw, dvh, svw, svh, vi, vb
    case cqi, cqb, cqw, cqh, mm, cm, pt, fr
    case percent = "%"
}

/// CSS length, percentage, and mathematical expression (`calc`, `min`, `max`, `clamp`).
public indirect enum CSSLength: CSSValue, ExpressibleByStringLiteral {
    case zero
    case dimension(Double, CSSLengthUnit)
    case auto
    case minContent
    case maxContent
    case fitContent
    case none
    case variable(CSSVariable<CSSLength>, fallback: CSSLength? = nil)
    case calc(CSSCalcExpr)
    case min([CSSLength])
    case max([CSSLength])
    case clamp(min: CSSLength, preferred: CSSLength, max: CSSLength)
    case env(String, fallback: CSSLength? = nil)
    case raw(String, CSSSourceLocation?)

    public static func min(_ values: CSSLength...) -> Self { .min(values) }
    public static func max(_ values: CSSLength...) -> Self { .max(values) }

    public var cssText: String {
        switch self {
            case .zero: return "0"
            case .dimension(let value, let unit):
                let formatted = CSSNumberFormat.format(value)
                if formatted == "0", unit != .percent, unit != .fr { return "0" }
                return "\(formatted)\(unit.rawValue)"
            case .auto: return "auto"
            case .minContent: return "min-content"
            case .maxContent: return "max-content"
            case .fitContent: return "fit-content"
            case .none: return "none"
            case .variable(let variable, let fallback): return variable.reference(fallback: fallback)
            case .calc(let expr): return "calc(\(expr.cssText))"
            case .min(let items): return "min(\(items.map(\.cssText).joined(separator: ",")))"
            case .max(let items): return "max(\(items.map(\.cssText).joined(separator: ",")))"
            case .clamp(let lo, let pref, let hi): return "clamp(\(lo.cssText),\(pref.cssText),\(hi.cssText))"
            case .env(let name, let fallback):
                if let fallback { return "env(\(name),\(fallback.cssText))" }
                return "env(\(name))"
            case .raw(let text, _): return text
        }
    }
}

/// Arithmetic AST for typed `calc(...)` expressions with CSS-required spaces around `+` and `-`.
public indirect enum CSSCalcExpr: CSSValue {
    case term(CSSLength)
    case add(CSSCalcExpr, CSSCalcExpr)
    case sub(CSSCalcExpr, CSSCalcExpr)
    case mul(CSSCalcExpr, Double)
    case div(CSSCalcExpr, Double)

    public var cssText: String {
        switch self {
            case .term(let length): length.cssText
            case .add(let a, let b): "\(a.cssText) + \(b.cssText)"
            case .sub(let a, let b): "\(a.cssText) - \(b.cssText)"
            case .mul(let a, let s): "\(a.parenthesizedIfAdditive) * \(CSSNumberFormat.format(s))"
            case .div(let a, let s): "\(a.parenthesizedIfAdditive) / \(CSSNumberFormat.format(s))"
        }
    }

    private var parenthesizedIfAdditive: String {
        switch self {
            case .add, .sub: "(\(cssText))"
            default: cssText
        }
    }
}
