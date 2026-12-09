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
