/// CSS duration (`ms`, `s`).
public enum CSSTime: CSSValue {
    case zero
    case ms(Double)
    case s(Double)

    public var cssText: String {
        switch self {
            case .zero: "0s"
            case .ms(let v): "\(CSSNumberFormat.format(v))ms"
            case .s(let v): "\(CSSNumberFormat.format(v))s"
        }
    }
}

/// CSS transition / animation timing function.
public enum CSSEasing: CSSValue {
    case ease
    case easeIn
    case easeOut
    case easeInOut
    case linear
    case cubicBezier(Double, Double, Double, Double)

    public var cssText: String {
        switch self {
            case .ease: "ease"
            case .easeIn: "ease-in"
            case .easeOut: "ease-out"
            case .easeInOut: "ease-in-out"
            case .linear: "linear"
            case .cubicBezier(let a, let b, let c, let d):
                "cubic-bezier(\(CSSNumberFormat.format(a)),\(CSSNumberFormat.format(b)),\(CSSNumberFormat.format(c)),\(CSSNumberFormat.format(d)))"
        }
    }
}
