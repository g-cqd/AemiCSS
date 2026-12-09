/// Typed CSS conditional at-rule predicates (`@media`, `@container`, `@supports`).
public indirect enum CSSCondition: Sendable, Hashable {
    case media(CSSMediaQuery)
    case container(name: String?, query: String)
    case supports(property: String, value: String)
    case rawSupports(String)

    public var atRuleHeader: String {
        switch self {
            case .media(let query):
                "@media \(query.cssText)"
            case .container(let name, let query):
                if let name { "@container \(name) (\(query))" } else { "@container (\(query))" }
            case .supports(let property, let value):
                "@supports (\(property): \(value))"
            case .rawSupports(let expr):
                "@supports \(expr)"
        }
    }

    public static func supportsCornerShape(_ shape: CSSVisualValue.CornerShape = .squircle) -> Self {
        .supports(property: "corner-shape", value: shape.cssText)
    }

    public static func containerWidthLessThan(_ name: String? = nil, _ width: CSSLength) -> Self {
        .container(name: name, query: "width < \(width.cssText)")
    }
}

/// Composable `@media` query predicates.
public indirect enum CSSMediaQuery: CSSValue {
    case screen
    case print
    case minWidth(CSSLength)
    case maxWidth(CSSLength)
    case pointerCoarse
    case pointerFine
    case prefersColorSchemeDark
    case prefersColorSchemeLight
    case prefersReducedMotion
    case and(CSSMediaQuery, CSSMediaQuery)
    case or([CSSMediaQuery])
    case raw(String)

    public static func && (lhs: Self, rhs: Self) -> Self { .and(lhs, rhs) }

    public static func || (lhs: Self, rhs: Self) -> Self {
        switch (lhs, rhs) {
            case (.or(let a), .or(let b)): .or(a + b)
            case (.or(let a), let b): .or(a + [b])
            case (let a, .or(let b)): .or([a] + b)
            default: .or([lhs, rhs])
        }
    }

    public var cssText: String {
        switch self {
            case .screen: "screen"
            case .print: "print"
            case .minWidth(let l): "(min-width:\(l.cssText))"
            case .maxWidth(let l): "(max-width:\(l.cssText))"
            case .pointerCoarse: "(pointer:coarse)"
            case .pointerFine: "(pointer:fine)"
            case .prefersColorSchemeDark: "(prefers-color-scheme:dark)"
            case .prefersColorSchemeLight: "(prefers-color-scheme:light)"
            case .prefersReducedMotion: "(prefers-reduced-motion:reduce)"
            case .and(let a, let b): "\(a.cssText) and \(b.cssText)"
            case .or(let items): items.map(\.cssText).joined(separator: ",")
            case .raw(let text): text
        }
    }
}
