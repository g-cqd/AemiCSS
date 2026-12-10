/// Result builder for declarative `@keyframes` stops (`From { ... }`, `At(45.pct) { ... }`, `To { ... }`).
@resultBuilder
public enum CSSKeyframesBuilder {
    public static func buildExpression(_ stop: CSSKeyframes.Stop) -> [CSSKeyframes.Stop] { [stop] }
    public static func buildExpression(_ stops: [CSSKeyframes.Stop]) -> [CSSKeyframes.Stop] { stops }
    public static func buildBlock(_ parts: [CSSKeyframes.Stop]...) -> [CSSKeyframes.Stop] { parts.flatMap(\.self) }
    public static func buildOptional(_ part: [CSSKeyframes.Stop]?) -> [CSSKeyframes.Stop] { part ?? [] }
    public static func buildEither(first: [CSSKeyframes.Stop]) -> [CSSKeyframes.Stop] { first }
    public static func buildEither(second: [CSSKeyframes.Stop]) -> [CSSKeyframes.Stop] { second }
    public static func buildArray(_ parts: [[CSSKeyframes.Stop]]) -> [CSSKeyframes.Stop] { parts.flatMap(\.self) }
}

private func extractDeclarations(from entries: [CSSRuleItem.Entry]) -> [CSSDeclaration] {
    entries.compactMap { entry in
        if case .declaration(let decl) = entry { return decl }
        return nil
    }
}

/// Declares a `@keyframes` at-rule inside a `@CSSStyleSheetBuilder` block.
public func Keyframes(_ name: String, @CSSKeyframesBuilder _ stops: () -> [CSSKeyframes.Stop]) -> CSSNode {
    CSSNode([.keyframes(CSSKeyframes(name: name, stops: stops()))])
}

/// Declares a `from` (0%) stop inside a `Keyframes` block.
public func From(@CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSKeyframes.Stop {
    CSSKeyframes.Stop("from", declarations: extractDeclarations(from: body()))
}

/// Declares a `to` (100%) stop inside a `Keyframes` block.
public func To(@CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSKeyframes.Stop {
    CSSKeyframes.Stop("to", declarations: extractDeclarations(from: body()))
}

/// Declares a percentage stop (e.g. `At(45.pct) { ... }`) inside a `Keyframes` block.
public func At(_ offset: CSSLength, @CSSRuleBuilder _ body: () -> [CSSRuleItem.Entry]) -> CSSKeyframes.Stop {
    CSSKeyframes.Stop(offset.cssText, declarations: extractDeclarations(from: body()))
}
