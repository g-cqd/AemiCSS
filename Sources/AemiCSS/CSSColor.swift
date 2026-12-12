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

    /// Resolves to a concrete `AemiColor.Layer` (RGB + opacity) when static, using W3C CSS Color 4/5
    /// compliant `AemiColor.ColorMix` (premultiplied alpha, `p2` normalization, cylindrical OKLCH hue
    /// interpolation, and OKLCH chroma gamut mapping).
    public func resolvedLayer(darkMode: Bool = false) -> Layer? {
        switch self {
            case .rgb(let rgb, let alpha):
                return Layer(rgb, opacity: alpha)
            case .oklab(let lab, let alpha):
                return Layer(lab.oklch.gamutMappedRGB, opacity: alpha)
            case .oklch(let lch, let alpha):
                return Layer(lch.gamutMappedRGB, opacity: alpha)
            case .hex(let raw):
                return Self.parseHexLayer(raw)
            case .lightDark(let light, let dark):
                return (darkMode ? dark : light).resolvedLayer(darkMode: darkMode)
            case .colorMix(let space, let c1, let p1, let c2, let p2):
                guard
                    let l1 = c1.resolvedLayer(darkMode: darkMode),
                    let l2 = c2.resolvedLayer(darkMode: darkMode)
                else {
                    return nil
                }
                let mixSpace: ColorMix.Space =
                    switch space {
                        case .srgb, .hsl: .srgb
                        case .srgbLinear: .srgbLinear
                        case .oklab, .lab: .oklab
                        case .oklch, .lch: .oklch
                    }
                return ColorMix.mix(
                    in: mixSpace,
                    first: l1,
                    firstPercent: p1,
                    second: l2,
                    secondPercent: p2
                )
            case .raw(let text, _):
                return Self.parseHexLayer(text)
            case .variable(_, let fallback):
                return fallback?.resolvedLayer(darkMode: darkMode)
            case .transparent:
                return Layer(RGB(red: 0, green: 0, blue: 0), opacity: 0.0)
            case .currentColor, .inherit:
                return nil
        }
    }

    /// Resolves to a concrete `AemiColor.RGB` when static (for light or dark scheme contrast checks).
    public func resolvedRGB(darkMode: Bool = false) -> RGB? {
        resolvedLayer(darkMode: darkMode)?.color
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

    static func shortenHex(_ raw: String) -> String {
        let lower = raw.lowercased()
        guard lower.hasPrefix("#"), lower.count == 7 else { return lower }
        let chars = Array(lower.dropFirst())
        guard chars.allSatisfy(\.isHexDigit) else { return raw }
        if chars[0] == chars[1], chars[2] == chars[3], chars[4] == chars[5] {
            return "#\(chars[0])\(chars[2])\(chars[4])"
        }
        return lower
    }

    private static func parseHexLayer(_ raw: String) -> Layer? {
        let trimmed = raw.trimmingPrefix { $0.isWhitespace }
        guard trimmed.hasPrefix("#") else { return nil }
        let body = trimmed.dropFirst()
        switch body.count {
            case 3, 6:
                return RGB(hex: String(trimmed)).map { Layer($0, opacity: 1.0) }
            case 4, 8:
                let rgbLen = body.count == 4 ? 3 : 6
                let alphaScale = body.count == 4 ? 17 : 1
                guard
                    let rgb = RGB(hex: "#\(body.prefix(rgbLen))"),
                    let aVal = Int(String(body.dropFirst(rgbLen)), radix: 16)
                else {
                    return nil
                }
                return Layer(rgb, opacity: Double(aVal * alphaScale) / 255.0)
            default:
                return nil
        }
    }
}
