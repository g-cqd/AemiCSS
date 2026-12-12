/// Unitless integer values conform to ``CSSValue`` so `CSSVariable<Int>` works directly
/// for grid columns, z-index scales, and numeric custom properties.
extension Int: CSSValue {
    public var cssText: String { String(self) }
}

extension CSSMediaQuery {
    /// Shorthand for ``prefersColorSchemeDark`` (`(prefers-color-scheme:dark)`).
    public static var dark: Self { .prefersColorSchemeDark }
    /// Shorthand for ``prefersColorSchemeLight`` (`(prefers-color-scheme:light)`).
    public static var light: Self { .prefersColorSchemeLight }
    /// Shorthand for ``prefersReducedMotion`` (`(prefers-reduced-motion:reduce)`).
    public static var reducedMotion: Self { .prefersReducedMotion }
}

extension CSSVisualValue {
    /// Typed CSS `appearance` property values.
    public enum Appearance: String, CSSValue {
        case none
        case auto
        public var cssText: String { rawValue }
    }

    /// Typed CSS `aspect-ratio` property values.
    public enum AspectRatio: CSSValue {
        case auto
        case ratio(Int, Int)
        case number(Double)

        public var cssText: String {
            switch self {
                case .auto: "auto"
                case .ratio(let w, let h): "\(w)/\(h)"
                case .number(let value): CSSNumberFormat.format(value)
            }
        }
    }
}

extension CSSRuleItem {
    private static func typedDecl(_ property: String, _ value: String) -> Self {
        Self(entries: [.declaration(CSSDeclaration(property: property, value: value))])
    }

    /// Sets `appearance` (for example, `.none` to reset native button/input chrome).
    public static func appearance(_ value: CSSVisualValue.Appearance) -> Self {
        typedDecl("appearance", value.cssText)
    }

    /// Sets `aspect-ratio` using a typed ``CSSVisualValue/AspectRatio``.
    public static func aspectRatio(_ value: CSSVisualValue.AspectRatio) -> Self {
        typedDecl("aspect-ratio", value.cssText)
    }

    /// Sets `aspect-ratio: w/h` (for example, `aspectRatio(1, 1)` or `aspectRatio(16, 9)`).
    public static func aspectRatio(_ width: Int, _ height: Int) -> Self {
        aspectRatio(.ratio(width, height))
    }

    /// Sets a decimal `aspect-ratio` (for example, `aspectRatio(1.5)`).
    public static func aspectRatio(_ value: Double) -> Self {
        aspectRatio(.number(value))
    }

    /// Sets a border shorthand from a border style alone (for example, `border(.none)`).
    public static func border(_ style: CSSVisualValue.BorderStyle) -> Self {
        typedDecl("border", style.cssText)
    }

    /// Sets a unitless numeric `line-height` (for example, `lineHeight(1.0)` or `lineHeight(1.45)`).
    public static func lineHeight(_ number: Double) -> Self {
        typedDecl("line-height", CSSNumberFormat.format(number))
    }

    /// Sets a unitless integer `line-height` (for example, `lineHeight(1)`).
    public static func lineHeight(_ number: Int) -> Self {
        typedDecl("line-height", String(number))
    }

    /// Nested `:active` pseudo-class block.
    public static func active(@CSSRuleBuilder _ body: () -> [Entry]) -> Self {
        Self(entries: [.nestedQualifier(.pseudoClass("active"), body())])
    }

    /// Nested `:disabled` pseudo-class block.
    public static func disabled(@CSSRuleBuilder _ body: () -> [Entry]) -> Self {
        Self(entries: [.nestedQualifier(.pseudoClass("disabled"), body())])
    }
}

public func appearance(_ value: CSSVisualValue.Appearance) -> CSSRuleItem { CSSRuleItem.appearance(value) }
public func aspectRatio(_ value: CSSVisualValue.AspectRatio) -> CSSRuleItem { CSSRuleItem.aspectRatio(value) }
public func aspectRatio(_ width: Int, _ height: Int) -> CSSRuleItem { CSSRuleItem.aspectRatio(width, height) }
public func aspectRatio(_ value: Double) -> CSSRuleItem { CSSRuleItem.aspectRatio(value) }
public func border(_ style: CSSVisualValue.BorderStyle) -> CSSRuleItem { CSSRuleItem.border(style) }
public func lineHeight(_ number: Double) -> CSSRuleItem { CSSRuleItem.lineHeight(number) }
public func lineHeight(_ number: Int) -> CSSRuleItem { CSSRuleItem.lineHeight(number) }
public func Active(@CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem { CSSRuleItem.active(body) }
public func Disabled(@CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem { CSSRuleItem.disabled(body) }
