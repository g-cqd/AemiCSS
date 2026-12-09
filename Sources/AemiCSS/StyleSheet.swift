/// A flattened, context-tagged CSS style rule ready for linting, optimization, and serialization.
public struct CSSFlatRule: Sendable, Hashable {
    public let layer: CSSLayer?
    public let conditions: [CSSCondition]
    public let selector: CSSSelector
    public let declarations: [CSSDeclaration]
    public let preserved: Bool

    public init(
        layer: CSSLayer? = nil,
        conditions: [CSSCondition] = [],
        selector: CSSSelector,
        declarations: [CSSDeclaration],
        preserved: Bool = false
    ) {
        self.layer = layer
        self.conditions = conditions
        self.selector = selector
        self.declarations = declarations
        self.preserved = preserved
    }
}

/// A `@font-face` declaration block.
public struct CSSFontFace: Sendable, Hashable {
    public let family: String
    public let src: String
    public let weight: CSSTypographyValue.FontWeight
    public let style: CSSTypographyValue.FontStyle
    public let display: CSSTypographyValue.FontDisplay

    public init(
        family: String,
        src: String,
        weight: CSSTypographyValue.FontWeight = .regular,
        style: CSSTypographyValue.FontStyle = .normal,
        display: CSSTypographyValue.FontDisplay = .swap
    ) {
        self.family = family
        self.src = src
        self.weight = weight
        self.style = style
        self.display = display
    }
}

/// A `@keyframes` block with percentage/keyword stops.
public struct CSSKeyframes: Sendable, Hashable {
    public struct Stop: Sendable, Hashable {
        public let label: String
        public let declarations: [CSSDeclaration]

        public init(_ label: String, declarations: [CSSDeclaration]) {
            self.label = label
            self.declarations = declarations
        }
    }

    public let name: String
    public let stops: [Stop]

    public init(name: String, stops: [Stop]) {
        self.name = name
        self.stops = stops
    }
}

/// Composable stylesheet statement supporting both leading-dot chaining inside `@CSSStyleSheetBuilder`
/// blocks and variadic/conditional composition.
public struct CSSNode: Sendable, Hashable {
    public indirect enum Entry: Sendable, Hashable {
        case layerOrder([CSSLayer])
        case layer(CSSLayer, [Entry])
        case condition(CSSCondition, [Entry])
        case rule(CSSSelector, [CSSRuleItem.Entry], preserved: Bool)
        case fontFace(CSSFontFace)
        case page([CSSDeclaration], pseudo: String?)
        case keyframes(CSSKeyframes)
    }

    public let entries: [Entry]

    public init(_ entries: [Entry] = []) {
        self.entries = entries
    }

    func appending(_ entry: Entry) -> Self {
        var next = entries
        next.append(entry)
        return Self(next)
    }

    public func fontFace(_ face: CSSFontFace) -> Self {
        appending(.fontFace(face))
    }

    public static func fontFace(_ face: CSSFontFace) -> Self {
        Self([.fontFace(face)])
    }

    public func fontFace(
        family: String,
        url: String,
        format: String = "woff2",
        weight: CSSTypographyValue.FontWeight = .regular,
        style: CSSTypographyValue.FontStyle = .normal,
        display: CSSTypographyValue.FontDisplay = .swap
    ) -> Self {
        appending(
            .fontFace(
                CSSFontFace(
                    family: family,
                    src: "url(\"\(url)\") format(\"\(format)\")",
                    weight: weight,
                    style: style,
                    display: display
                )
            )
        )
    }

    public static func fontFace(
        family: String,
        url: String,
        format: String = "woff2",
        weight: CSSTypographyValue.FontWeight = .regular,
        style: CSSTypographyValue.FontStyle = .normal,
        display: CSSTypographyValue.FontDisplay = .swap
    ) -> Self {
        Self().fontFace(family: family, url: url, format: format, weight: weight, style: style, display: display)
    }
}

/// A composable, strongly typed CSS stylesheet.
public struct StyleSheet: Sendable, Hashable {
    public let entries: [CSSNode.Entry]

    public init(entries: [CSSNode.Entry] = []) {
        self.entries = entries
    }

    public init(@CSSStyleSheetBuilder _ content: () -> [CSSNode.Entry]) {
        self.entries = content()
    }

    public static func + (lhs: Self, rhs: Self) -> Self {
        Self(entries: lhs.entries + rhs.entries)
    }

    /// Flattens nested rules, pseudos, and at-rules into canonical ordered rules plus at-rule blocks.
    public func flattened() -> FlattenedStyleSheet {
        var result = FlattenedStyleSheet()
        flatten(entries: entries, layer: nil, conditions: [], into: &result)
        return result
    }

    private func flatten(
        entries: [CSSNode.Entry],
        layer: CSSLayer?,
        conditions: [CSSCondition],
        into out: inout FlattenedStyleSheet
    ) {
        for entry in entries {
            switch entry {
                case .layerOrder(let layers):
                    for l in layers where !out.layerOrder.contains(l) { out.layerOrder.append(l) }
                case .layer(let subLayer, let children):
                    if !out.layerOrder.contains(subLayer) { out.layerOrder.append(subLayer) }
                    flatten(entries: children, layer: subLayer, conditions: conditions, into: &out)
                case .condition(let cond, let children):
                    flatten(entries: children, layer: layer, conditions: conditions + [cond], into: &out)
                case .rule(let selector, let items, let preserved):
                    flattenRule(
                        selector: selector,
                        items: items,
                        layer: layer,
                        conditions: conditions,
                        preserved: preserved,
                        into: &out
                    )
                case .fontFace(let face):
                    out.fontFaces.append(face)
                case .page(let decls, let pseudo):
                    if !decls.isEmpty {
                        out.pageRules.append(CSSPageRule(pseudo: pseudo, declarations: deduplicate(decls)))
                    }
                case .keyframes(let kf):
                    out.keyframes.append(kf)
            }
        }
    }

    private func flattenRule(
        selector: CSSSelector,
        items: [CSSRuleItem.Entry],
        layer: CSSLayer?,
        conditions: [CSSCondition],
        preserved: Bool,
        into out: inout FlattenedStyleSheet
    ) {
        var directDecls: [CSSDeclaration] = []
        var nested: [CSSRuleItem.Entry] = []
        for item in items {
            if case .declaration(let decl) = item { directDecls.append(decl) } else { nested.append(item) }
        }
        if !directDecls.isEmpty {
            out.rules.append(
                CSSFlatRule(
                    layer: layer,
                    conditions: conditions,
                    selector: selector,
                    declarations: deduplicate(directDecls),
                    preserved: preserved
                )
            )
        }
        for child in nested {
            switch child {
                case .declaration:
                    break
                case .nestedQualifier(let qualifier, let subItems):
                    flattenRule(
                        selector: selector.appending(qualifier),
                        items: subItems,
                        layer: layer,
                        conditions: conditions,
                        preserved: preserved,
                        into: &out
                    )
                case .nestedCombined(let combinator, let rhs, let subItems):
                    let combined: CSSSelector =
                        switch selector {
                            case .list(let items): .list(items.map { .combined($0, combinator, rhs) })
                            default: .combined(selector, combinator, rhs)
                        }
                    flattenRule(
                        selector: combined,
                        items: subItems,
                        layer: layer,
                        conditions: conditions,
                        preserved: preserved,
                        into: &out
                    )
                case .nestedCondition(let cond, let subItems):
                    flattenRule(
                        selector: selector,
                        items: subItems,
                        layer: layer,
                        conditions: conditions + [cond],
                        preserved: preserved,
                        into: &out
                    )
            }
        }
    }

    private func deduplicate(_ decls: [CSSDeclaration]) -> [CSSDeclaration] {
        var result: [CSSDeclaration] = []
        for decl in decls {
            if let existing = result.firstIndex(where: { $0.property == decl.property }) {
                if !result[existing].isImportant || decl.isImportant {
                    result.remove(at: existing)
                    result.append(decl)
                }
            } else {
                result.append(decl)
            }
        }
        return result
    }
}

/// Flattened `@page` block.
public struct CSSPageRule: Sendable, Hashable {
    public let pseudo: String?
    public let declarations: [CSSDeclaration]

    public init(pseudo: String? = nil, declarations: [CSSDeclaration]) {
        self.pseudo = pseudo
        self.declarations = declarations
    }
}

/// Flattened representation of a `StyleSheet` consumed by `AemiCSSLinter`, `AemiCSSOptimizer`, and `CSSSerializer`.
public struct FlattenedStyleSheet: Sendable, Hashable {
    public var layerOrder: [CSSLayer]
    public var fontFaces: [CSSFontFace]
    public var pageRules: [CSSPageRule]
    public var keyframes: [CSSKeyframes]
    public var rules: [CSSFlatRule]

    public init(
        layerOrder: [CSSLayer] = [],
        fontFaces: [CSSFontFace] = [],
        pageRules: [CSSPageRule] = [],
        keyframes: [CSSKeyframes] = [],
        rules: [CSSFlatRule] = []
    ) {
        self.layerOrder = layerOrder
        self.fontFaces = fontFaces
        self.pageRules = pageRules
        self.keyframes = keyframes
        self.rules = rules
    }
}
