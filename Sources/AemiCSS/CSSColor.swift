public import AemiColor

/// Color interpolation space used by `color-mix(in <space>, ...)`.
public enum CSSColorSpace: String, Sendable, Hashable {
    case srgb
    case srgbLinear = "srgb-linear"
    case oklab
    case oklch
    case lab
    case lch
    case hsl
}

/// A strongly typed CSS color bridging `AemiColor` (`RGB`, `OKLab`, `OKLCH`), CSS Color 4/5
/// functions (`light-dark`, `color-mix`), typed variables, and lint-tracked string literals.
public indirect enum CSSColor: CSSValue, ExpressibleByStringLiteral {
    case rgb(RGB, alpha: Double = 1.0)
    case oklab(OKLab, alpha: Double = 1.0)
    case oklch(OKLCH, alpha: Double = 1.0)
    case hex(String)
    case lightDark(CSSColor, CSSColor)
    case colorMix(
        space: CSSColorSpace,
        first: CSSColor,
        firstPercent: Double?,
        second: CSSColor,
        secondPercent: Double?
    )
    case variable(CSSVariable<CSSColor>, fallback: CSSColor? = nil)
    case currentColor
    case transparent
    case inherit
    case raw(String, CSSSourceLocation?)

    /// Internal/macro-validated hex color constructor emitted by `#cssColor(...)`.
    public static func validatedHex(_ normalizedHex: String) -> Self {
        .hex(normalizedHex)
    }

    public static func srgb(_ rgb: RGB, alpha: Double = 1.0) -> Self {
        .rgb(rgb, alpha: alpha)
    }

    public static func colorMix(
        in space: CSSColorSpace,
        _ first: CSSColor,
        _ firstPercent: Double? = nil,
        _ second: CSSColor,
        _ secondPercent: Double? = nil
    ) -> Self {
        .colorMix(
            space: space,
            first: first,
            firstPercent: firstPercent,
            second: second,
            secondPercent: secondPercent
        )
    }

    /// Resolves to a concrete `AemiColor.RGB` when static (for light or dark scheme contrast checks).
    public func resolvedRGB(darkMode: Bool = false) -> RGB? {
        switch self {
            case .rgb(let rgb, _):
                return rgb
            case .oklab(let lab, _):
                return lab.rgb
            case .oklch(let lch, _):
                return lch.oklab.rgb
            case .hex(let raw):
                return Self.parseHexRGB(raw)
            case .lightDark(let light, let dark):
                return (darkMode ? dark : light).resolvedRGB(darkMode: darkMode)
            case .colorMix(let space, let c1, let p1, let c2, _):
                guard let r1 = c1.resolvedRGB(darkMode: darkMode), let r2 = c2.resolvedRGB(darkMode: darkMode) else {
                    return nil
                }
                let t = min(max((p1 ?? 50.0) / 100.0, 0.0), 1.0)
                let mix: (Double, Double) -> Double = { $0 * t + $1 * (1 - t) }
                if space == .oklab || space == .oklch {
                    let a = OKLab(r1)
                    let b = OKLab(r2)
                    return OKLab(lightness: mix(a.lightness, b.lightness), a: mix(a.a, b.a), b: mix(a.b, b.b)).rgb
                }
                return RGB(red: mix(r1.red, r2.red), green: mix(r1.green, r2.green), blue: mix(r1.blue, r2.blue))
            case .raw(let text, _):
                return Self.parseHexRGB(text)
            case .variable(_, let fallback):
                return fallback?.resolvedRGB(darkMode: darkMode)
            case .currentColor, .transparent, .inherit:
                return nil
        }
    }

    public var cssText: String {
        switch self {
            case .rgb(let rgb, let alpha):
                let r = Int((rgb.red * 255.0).rounded())
                let g = Int((rgb.green * 255.0).rounded())
                let b = Int((rgb.blue * 255.0).rounded())
                if alpha >= 0.9999 {
                    return Self.compactHex(r: r, g: g, b: b)
                }
                return "rgb(\(r) \(g) \(b)/\(CSSNumberFormat.format(alpha, maxFractionDigits: 3)))"
            case .oklab(let lab, let alpha):
                let l = CSSNumberFormat.format(lab.lightness, maxFractionDigits: 4)
                let a = CSSNumberFormat.format(lab.a, maxFractionDigits: 4)
                let b = CSSNumberFormat.format(lab.b, maxFractionDigits: 4)
                if alpha >= 0.9999 { return "oklab(\(l) \(a) \(b))" }
                return "oklab(\(l) \(a) \(b)/\(CSSNumberFormat.format(alpha, maxFractionDigits: 3)))"
            case .oklch(let lch, let alpha):
                let l = CSSNumberFormat.format(lch.lightness, maxFractionDigits: 4)
                let c = CSSNumberFormat.format(lch.chroma, maxFractionDigits: 4)
                let h = CSSNumberFormat.format(lch.hueDegrees, maxFractionDigits: 2)
                if alpha >= 0.9999 { return "oklch(\(l) \(c) \(h))" }
                return "oklch(\(l) \(c) \(h)/\(CSSNumberFormat.format(alpha, maxFractionDigits: 3)))"
            case .hex(let raw):
                return Self.shortenHex(raw)
            case .lightDark(let light, let dark):
                return "light-dark(\(light.cssText),\(dark.cssText))"
            case .colorMix(let space, let c1, let p1, let c2, let p2):
                let s1 = p1.map { "\(c1.cssText) \(CSSNumberFormat.format($0))%" } ?? c1.cssText
                let s2 = p2.map { "\(c2.cssText) \(CSSNumberFormat.format($0))%" } ?? c2.cssText
                return "color-mix(in \(space.rawValue),\(s1),\(s2))"
            case .variable(let variable, let fallback):
                return variable.reference(fallback: fallback)
            case .currentColor:
                return "currentColor"
            case .transparent:
                return "transparent"
            case .inherit:
                return "inherit"
            case .raw(let text, _):
                return text
        }
    }

    private static func compactHex(r: Int, g: Int, b: Int) -> String {
        let rr = hexByte(r)
        let gg = hexByte(g)
        let bb = hexByte(b)
        return shortenHex("#\(rr)\(gg)\(bb)")
    }

    private static func hexByte(_ value: Int) -> String {
        let clamped = min(max(value, 0), 255)
        let table = Array("0123456789abcdef")
        return String([table[clamped >> 4], table[clamped & 0xF]])
    }

    private static func shortenHex(_ raw: String) -> String {
        let lower = raw.lowercased()
        guard lower.hasPrefix("#"), lower.count == 7 else { return lower }
        let chars = Array(lower.dropFirst())
        if chars[0] == chars[1], chars[2] == chars[3], chars[4] == chars[5] {
            return "#\(chars[0])\(chars[2])\(chars[4])"
        }
        return lower
    }

    private static func parseHexRGB(_ raw: String) -> RGB? {
        let trimmed = raw.trimmingPrefix { $0.isWhitespace }
        guard trimmed.hasPrefix("#") else { return nil }
        let body = trimmed.dropFirst()
        if body.count == 3 || body.count == 6 {
            return RGB(hex: String(trimmed))
        }
        if body.count == 4 {
            return RGB(hex: String(body.prefix(3)))
        }
        if body.count == 8 {
            return RGB(hex: String(body.prefix(6)))
        }
        return nil
    }
}
