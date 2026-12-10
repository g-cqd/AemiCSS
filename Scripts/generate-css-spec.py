#!/usr/bin/env python3
"""Generates W3C CSS shorthand maps, length constructors, calc operators, and result builders."""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GEN_DIR = ROOT / "Sources" / "AemiCSS" / "Generated"

SHORTHANDS_BODY = """extension CSSDeclaration {
    /// Expands W3C CSS shorthands into their affected longhand properties for CSDG conflict analysis.
    public var affectedLonghands: [String] {
        Self.shorthandTable[property] ?? [property]
    }

    private static let shorthandTable: [String: [String]] = [
        "margin": ["margin-top", "margin-right", "margin-bottom", "margin-left", "margin-block-start", "margin-block-end", "margin-inline-start", "margin-inline-end"],
        "margin-block": ["margin-block-start", "margin-block-end", "margin-top", "margin-bottom"],
        "margin-inline": ["margin-inline-start", "margin-inline-end", "margin-left", "margin-right"],
        "padding": ["padding-top", "padding-right", "padding-bottom", "padding-left", "padding-block-start", "padding-block-end", "padding-inline-start", "padding-inline-end"],
        "padding-block": ["padding-block-start", "padding-block-end", "padding-top", "padding-bottom"],
        "padding-inline": ["padding-inline-start", "padding-inline-end", "padding-left", "padding-right"],
        "border": ["border-width", "border-style", "border-color", "border-top", "border-right", "border-bottom", "border-left", "border-block-start", "border-block-end", "border-inline-start", "border-inline-end"],
        "background": ["background-color", "background-image", "background-position", "background-size", "background-repeat"],
        "flex": ["flex-grow", "flex-shrink", "flex-basis"],
        "gap": ["row-gap", "column-gap"],
        "inset": ["top", "right", "bottom", "left", "inset-block-start", "inset-block-end", "inset-inline-start", "inset-inline-end"],
        "inset-inline": ["inset-inline-start", "inset-inline-end", "left", "right"],
        "inset-block": ["inset-block-start", "inset-block-end", "top", "bottom"],
        "overflow": ["overflow-x", "overflow-y"],
        "text-decoration": ["text-decoration-line", "text-decoration-style", "text-decoration-color"],
        "outline": ["outline-width", "outline-style", "outline-color"]
    ]
}
"""

PSEUDOS = [
    ("hover", "pseudoClass", "hover"),
    ("focus", "pseudoClass", "focus"),
    ("focusVisible", "pseudoClass", "focus-visible"),
    ("firstChild", "pseudoClass", "first-child"),
    ("lastChild", "pseudoClass", "last-child"),
    ("before", "pseudoElement", "before"),
    ("after", "pseudoElement", "after"),
    ("marker", "pseudoElement", "marker"),
    ("webkitScrollbar", "pseudoElement", "-webkit-scrollbar"),
]

COMBINATORS = [
    ("child", "child"),
    ("descendant", "descendant"),
    ("adjacentSibling", "nextSibling"),
    ("subsequentSibling", "subsequentSibling"),
]

UNITS = [
    "px", "rem", "em", "ch", "ex", "vw", "vh", "dvw", "dvh", "svw", "svh",
    "vi", "vb", "cqi", "cqb", "cqw", "cqh", "mm", "cm", "pt", "fr", "percent"
]


def build_generated_builders() -> str:
    lines = ["extension CSSColor {"]
    lines.append("    public init(stringLiteral value: String) { self = .raw(value, nil) }")
    lines.append("    public static func literal(_ raw: String, fileID: String = #fileID, line: Int = #line) -> Self { .raw(raw, CSSSourceLocation(fileID: fileID, line: line)) }")
    lines.append("    public static func `var`(_ variable: CSSVariable<CSSColor>, fallback: CSSColor? = nil) -> Self { .variable(variable, fallback: fallback) }")
    lines.append("}\n")
    lines.append("extension CSSLength {")
    lines.append("    public init(stringLiteral value: String) { self = .raw(value, nil) }")
    lines.append("    public static func literal(_ raw: String, fileID: String = #fileID, line: Int = #line) -> Self { .raw(raw, CSSSourceLocation(fileID: fileID, line: line)) }")
    lines.append("    public static func `var`(_ variable: CSSVariable<CSSLength>, fallback: CSSLength? = nil) -> Self { .variable(variable, fallback: fallback) }")
    for unit in UNITS:
        lines.append(f"    public static func {unit}(_ value: Double) -> Self {{ .dimension(value, .{unit}) }}")
    lines.append("}\n")

    lines.append("extension Double {")
    for unit in UNITS:
        prop = "pct" if unit == "percent" else unit
        lines.append(f"    public var {prop}: CSSLength {{ .dimension(self, .{unit}) }}")
    lines.append("    public var ms: CSSTime { .ms(self) }")
    lines.append("    public var s: CSSTime { .s(self) }")
    lines.append("}\n")

    lines.append("extension Int {")
    for unit in UNITS:
        prop = "pct" if unit == "percent" else unit
        lines.append(f"    public var {prop}: CSSLength {{ .dimension(Double(self), .{unit}) }}")
    lines.append("    public var ms: CSSTime { .ms(Double(self)) }")
    lines.append("    public var s: CSSTime { .s(Double(self)) }")
    lines.append("}\n")

    lines.append("extension CSSCalcExpr {")
    lines.append("    public static func + (lhs: Self, rhs: Self) -> Self { .add(lhs, rhs) }")
    lines.append("    public static func + (lhs: Self, rhs: CSSLength) -> Self { .add(lhs, .term(rhs)) }")
    lines.append("    public static func + (lhs: CSSLength, rhs: Self) -> Self { .add(.term(lhs), rhs) }")
    lines.append("    public static func - (lhs: Self, rhs: Self) -> Self { .sub(lhs, rhs) }")
    lines.append("    public static func - (lhs: Self, rhs: CSSLength) -> Self { .sub(lhs, .term(rhs)) }")
    lines.append("    public static func - (lhs: CSSLength, rhs: Self) -> Self { .sub(.term(lhs), rhs) }")
    lines.append("    public static func * (lhs: Self, rhs: Double) -> Self { .mul(lhs, rhs) }")
    lines.append("    public static func * (lhs: Double, rhs: Self) -> Self { .mul(rhs, lhs) }")
    lines.append("    public static func / (lhs: Self, rhs: Double) -> Self { .div(lhs, rhs) }")
    lines.append("}\n")

    lines.append("extension CSSRuleItem {")
    for fn, kind, css in PSEUDOS:
        lines.append(f'    public func {fn}(@CSSRuleBuilder _ body: () -> [Entry]) -> Self {{ appending(.nestedQualifier(.{kind}("{css}"), body())) }}')
        lines.append(f'    public static func {fn}(@CSSRuleBuilder _ body: () -> [Entry]) -> Self {{ Self().{fn}(body) }}')
    lines.append('    public func qualifier(_ selector: CSSSelector, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { appending(.nestedQualifier(selector, body())) }')
    lines.append('    public static func qualifier(_ selector: CSSSelector, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { Self().qualifier(selector, body) }')
    for fn, comb in COMBINATORS:
        lines.append(f'    public func {fn}(_ selector: CSSSelector, @CSSRuleBuilder _ body: () -> [Entry]) -> Self {{ appending(.nestedCombined(.{comb}, selector, body())) }}')
        lines.append(f'    public static func {fn}(_ selector: CSSSelector, @CSSRuleBuilder _ body: () -> [Entry]) -> Self {{ Self().{fn}(selector, body) }}')
    lines.append('    public func media(_ query: CSSMediaQuery, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { appending(.nestedCondition(.media(query), body())) }')
    lines.append('    public static func media(_ query: CSSMediaQuery, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { Self().media(query, body) }')
    lines.append('    public func supports(_ condition: CSSCondition, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { appending(.nestedCondition(condition, body())) }')
    lines.append('    public static func supports(_ condition: CSSCondition, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { Self().supports(condition, body) }')
    lines.append('    public func container(name: String? = nil, _ query: String, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { appending(.nestedCondition(.container(name: name, query: query), body())) }')
    lines.append('    public static func container(name: String? = nil, _ query: String, @CSSRuleBuilder _ body: () -> [Entry]) -> Self { Self().container(name: name, query, body) }')
    lines.append("}\n")

    lines.append("extension CSSNode {")
    lines.append('    public func layerOrder(_ layers: CSSLayer...) -> Self { appending(.layerOrder(layers)) }')
    lines.append('    public static func layerOrder(_ layers: CSSLayer...) -> Self { Self([.layerOrder(layers)]) }')
    lines.append('    public func layer(_ layer: CSSLayer, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { appending(.layer(layer, body())) }')
    lines.append('    public static func layer(_ layer: CSSLayer, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { Self().layer(layer, body) }')
    lines.append('    public func media(_ query: CSSMediaQuery, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { appending(.condition(.media(query), body())) }')
    lines.append('    public static func media(_ query: CSSMediaQuery, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { Self().media(query, body) }')
    lines.append('    public func supports(_ condition: CSSCondition, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { appending(.condition(condition, body())) }')
    lines.append('    public static func supports(_ condition: CSSCondition, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { Self().supports(condition, body) }')
    lines.append('    public func container(name: String? = nil, _ query: String, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { appending(.condition(.container(name: name, query: query), body())) }')
    lines.append('    public static func container(name: String? = nil, _ query: String, @CSSStyleSheetBuilder _ body: () -> [Entry]) -> Self { Self().container(name: name, query, body) }')
    lines.append('    public func rule(_ selector: CSSSelector, preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> Self { appending(.rule(selector, body(), preserved: preserved)) }')
    lines.append('    public static func rule(_ selector: CSSSelector, preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> Self { Self().rule(selector, preserved: preserved, body) }')
    lines.append('    public func rule(_ selectors: CSSSelector..., preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> Self { let s: CSSSelector = selectors.count == 1 ? selectors[0] : .list(selectors); return appending(.rule(s, body(), preserved: preserved)) }')
    lines.append('    public static func rule(_ selectors: CSSSelector..., preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> Self { let s: CSSSelector = selectors.count == 1 ? selectors[0] : .list(selectors); return Self([.rule(s, body(), preserved: preserved)]) }')
    lines.append('    public func rule(_ selector: CSSSelector, _ items: CSSRuleItem...) -> Self { appending(.rule(selector, items.flatMap(\\.entries), preserved: false)) }')
    lines.append('    public static func rule(_ selector: CSSSelector, _ items: CSSRuleItem...) -> Self { Self([.rule(selector, items.flatMap(\\.entries), preserved: false)]) }')
    lines.append('    public func page(pseudo: String? = nil, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> Self { let d = body().compactMap { if case .declaration(let x) = $0 { return x }; return nil }; return appending(.page(d, pseudo: pseudo)) }')
    lines.append('    public static func page(pseudo: String? = nil, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> Self { Self().page(pseudo: pseudo, body) }')
    lines.append("}\n")

    lines.append("extension CSSSelector {")
    for fn, kind, css in PSEUDOS:
        lines.append(f'    public var {fn}: CSSSelector {{ appending(.{kind}("{css}")) }}')
    lines.append("}\n")

    # Top-level v3 statement-based stylesheet & rule block DSL
    lines.append("""// MARK: - v3 Statement-Based Stylesheet & Rule Block DSL

public func LayerOrder(_ layers: CSSLayer...) -> CSSNode {
    CSSNode([.layerOrder(layers)])
}
public func Layer(_ layer: CSSLayer, @CSSStyleSheetBuilder _ body: () -> [CSSNode.Entry]) -> CSSNode {
    CSSNode.layer(layer, body)
}
public func Rule(_ selector: CSSSelector, preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSNode {
    CSSNode.rule(selector, preserved: preserved, body)
}
public func Rule(_ selectors: CSSSelector..., preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSNode {
    let combined: CSSSelector = selectors.count == 1 ? selectors[0] : .list(selectors)
    return CSSNode.rule(combined, preserved: preserved, body)
}
public func Rule(_ cssClass: CSSClass, preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSNode {
    CSSNode.rule(.class(cssClass), preserved: preserved, body)
}
public func Rule(_ classes: CSSClass..., preserved: Bool = false, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSNode {
    let combined: CSSSelector = classes.count == 1 ? .class(classes[0]) : .list(classes.map(CSSSelector.class))
    return CSSNode.rule(combined, preserved: preserved, body)
}
public func Media(_ query: CSSMediaQuery, @CSSStyleSheetBuilder _ body: () -> [CSSNode.Entry]) -> CSSNode {
    CSSNode.media(query, body)
}
public func Supports(_ condition: CSSCondition, @CSSStyleSheetBuilder _ body: () -> [CSSNode.Entry]) -> CSSNode {
    CSSNode.supports(condition, body)
}
public func Container(name: String? = nil, _ query: String, @CSSStyleSheetBuilder _ body: () -> [CSSNode.Entry]) -> CSSNode {
    CSSNode.container(name: name, query, body)
}
public func FontFace(
    family: String,
    url: String,
    format: String = "woff2",
    weight: CSSTypographyValue.FontWeight = .regular,
    style: CSSTypographyValue.FontStyle = .normal,
    display: CSSTypographyValue.FontDisplay = .swap
) -> CSSNode {
    CSSNode.fontFace(family: family, url: url, format: format, weight: weight, style: style, display: display)
}
public func PageRule(pseudo: String? = nil, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSNode {
    CSSNode.page(pseudo: pseudo, body)
}
""")
    for fn, kind, css in PSEUDOS:
        pascal = fn[0].upper() + fn[1:]
        lines.append(f'public func {pascal}(@CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem {{ CSSRuleItem.{fn}(body) }}')
    lines.append('public func Qualifier(_ selector: CSSSelector, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem { CSSRuleItem.qualifier(selector, body) }')
    for fn, comb in COMBINATORS:
        pascal = fn[0].upper() + fn[1:]
        lines.append(f'public func {pascal}(_ selector: CSSSelector, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem {{ CSSRuleItem.{fn}(selector, body) }}')
        lines.append(f'public func {pascal}(_ cssClass: CSSClass, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem {{ CSSRuleItem.{fn}(.class(cssClass), body) }}')
    lines.append('public func Media(_ query: CSSMediaQuery, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem { CSSRuleItem.media(query, body) }')
    lines.append('public func Supports(_ condition: CSSCondition, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem { CSSRuleItem.supports(condition, body) }')
    lines.append('public func Container(name: String? = nil, _ query: String, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSRuleItem { CSSRuleItem.container(name: name, query, body) }\n')

    lines.append("""@resultBuilder
public enum CSSRuleBuilder {
    public static func buildBlock(_ parts: [CSSRuleItem.Entry]...) -> [CSSRuleItem.Entry] { parts.flatMap(\\.self) }
    public static func buildExpression(_ item: CSSRuleItem) -> [CSSRuleItem.Entry] { item.entries }
    public static func buildExpression(_ items: [CSSRuleItem]) -> [CSSRuleItem.Entry] { items.flatMap(\\.entries) }
    public static func buildOptional(_ items: [CSSRuleItem.Entry]?) -> [CSSRuleItem.Entry] { items ?? [] }
    public static func buildEither(first items: [CSSRuleItem.Entry]) -> [CSSRuleItem.Entry] { items }
    public static func buildEither(second items: [CSSRuleItem.Entry]) -> [CSSRuleItem.Entry] { items }
    public static func buildArray(_ groups: [[CSSRuleItem.Entry]]) -> [CSSRuleItem.Entry] { groups.flatMap(\\.self) }
}

@resultBuilder
public enum CSSStyleSheetBuilder {
    public static func buildBlock(_ parts: [CSSNode.Entry]...) -> [CSSNode.Entry] { parts.flatMap(\\.self) }
    public static func buildExpression(_ node: CSSNode) -> [CSSNode.Entry] { node.entries }
    public static func buildExpression(_ nodes: [CSSNode]) -> [CSSNode.Entry] { nodes.flatMap(\\.entries) }
    public static func buildExpression(_ sheet: StyleSheet) -> [CSSNode.Entry] { sheet.entries }
    public static func buildOptional(_ nodes: [CSSNode.Entry]?) -> [CSSNode.Entry] { nodes ?? [] }
    public static func buildEither(first nodes: [CSSNode.Entry]) -> [CSSNode.Entry] { nodes }
    public static func buildEither(second nodes: [CSSNode.Entry]) -> [CSSNode.Entry] { nodes }
    public static func buildArray(_ groups: [[CSSNode.Entry]]) -> [CSSNode.Entry] { groups.flatMap(\\.self) }
}
""")
    return "\n".join(lines)


if __name__ == "__main__":
    GEN_DIR.mkdir(parents=True, exist_ok=True)
    for name, body in [
        ("CSSShorthands+Generated.swift", SHORTHANDS_BODY),
        ("CSSBuilders+Generated.swift", build_generated_builders()),
    ]:
        (GEN_DIR / name).write_text("// Generated by Scripts/generate-css-spec.py. Do not edit.\n\n" + body, encoding="utf-8")
        print(f"Generated {name}")
