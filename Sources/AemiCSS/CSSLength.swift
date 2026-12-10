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
            case .add(let a, let b): "\(a.additiveOperandText) + \(b.additiveOperandText)"
            case .sub(let a, let b): "\(a.additiveOperandText) - \(b.additiveOperandText)"
            case .mul(let a, let s): "\(a.parenthesizedIfAdditive) * \(CSSNumberFormat.format(s))"
            case .div(let a, let s): "\(a.parenthesizedIfAdditive) / \(CSSNumberFormat.format(s))"
        }
    }

    /// CSS Values 4 forbids unitless `0` as an additive operand in `calc()`; emit `0px` instead.
    private var additiveOperandText: String {
        if case .term(.zero) = self { return "0px" }
        return cssText
    }

    private var parenthesizedIfAdditive: String {
        switch self {
            case .add, .sub: "(\(cssText))"
            default: cssText
        }
    }
}

extension CSSLength {
    /// Unwraps `.calc(expr)` so chained `+`/`-`/`*`/`/` flatten into a single `calc(...)`.
    public var asCalcExpr: CSSCalcExpr {
        if case .calc(let expr) = self { return expr }
        return .term(self)
    }

    /// Identity overload so `.calc(a + b)` stays source-compatible when `+`/`-` return `CSSLength`.
    public static func calc(_ length: CSSLength) -> CSSLength {
        if case .calc = length { return length }
        return .calc(.term(length))
    }

    /// Unary negation: `-0.55.rem` emits `-0.55rem`; `-ThemeVars.space4` emits `calc(var(--space-4) * -1)`.
    public static prefix func - (length: CSSLength) -> CSSLength {
        switch length {
            case .zero: .zero
            case .dimension(let value, let unit): .dimension(-value, unit)
            default: .calc(.mul(length.asCalcExpr, -1))
        }
    }

    public static func + (lhs: CSSLength, rhs: CSSLength) -> CSSLength {
        .calc(.add(lhs.asCalcExpr, rhs.asCalcExpr))
    }
    public static func - (lhs: CSSLength, rhs: CSSLength) -> CSSLength {
        .calc(.sub(lhs.asCalcExpr, rhs.asCalcExpr))
    }
    public static func * (lhs: CSSLength, rhs: Double) -> CSSLength {
        .calc(.mul(lhs.asCalcExpr, rhs))
    }
    public static func * (lhs: Double, rhs: CSSLength) -> CSSLength {
        .calc(.mul(rhs.asCalcExpr, lhs))
    }
    public static func / (lhs: CSSLength, rhs: Double) -> CSSLength {
        .calc(.div(lhs.asCalcExpr, rhs))
    }
}

extension CSSVariable where Value == CSSLength {
    public static prefix func - (variable: Self) -> CSSLength {
        -.variable(variable)
    }
    public static func + (lhs: Self, rhs: Self) -> CSSLength {
        CSSLength.variable(lhs) + CSSLength.variable(rhs)
    }
    public static func + (lhs: Self, rhs: CSSLength) -> CSSLength {
        CSSLength.variable(lhs) + rhs
    }
    public static func + (lhs: CSSLength, rhs: Self) -> CSSLength {
        lhs + CSSLength.variable(rhs)
    }
    public static func - (lhs: Self, rhs: Self) -> CSSLength {
        CSSLength.variable(lhs) - CSSLength.variable(rhs)
    }
    public static func - (lhs: Self, rhs: CSSLength) -> CSSLength {
        CSSLength.variable(lhs) - rhs
    }
    public static func - (lhs: CSSLength, rhs: Self) -> CSSLength {
        lhs - CSSLength.variable(rhs)
    }
    public static func * (lhs: Self, rhs: Double) -> CSSLength {
        CSSLength.variable(lhs) * rhs
    }
    public static func * (lhs: Double, rhs: Self) -> CSSLength {
        lhs * CSSLength.variable(rhs)
    }
    public static func / (lhs: Self, rhs: Double) -> CSSLength {
        CSSLength.variable(lhs) / rhs
    }
}
