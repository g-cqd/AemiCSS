/// Composable CSS rule body element supporting both leading-dot chaining inside `@CSSRuleBuilder`
/// blocks and comma-separated variadic arguments.
public struct CSSRuleItem: Sendable, Hashable {
    public indirect enum Entry: Sendable, Hashable {
        case declaration(CSSDeclaration)
        case nestedQualifier(CSSSelector, [Entry])
        case nestedCombined(CSSCombinator, CSSSelector, [Entry])
        case nestedCondition(CSSCondition, [Entry])
    }

    public let entries: [Entry]

    public init(entries: [Entry] = []) { self.entries = entries }
    func appending(_ entry: Entry) -> Self { Self(entries: entries + [entry]) }

    /// Marks the most recent declaration in this chain as `!important`.
    public func important() -> Self {
        guard let last = entries.last, case .declaration(let d) = last else { return self }
        let updated = Entry.declaration(
            CSSDeclaration(
                property: d.property,
                value: d.value,
                isImportant: true,
                sourceLocation: d.sourceLocation,
                colorValue: d.colorValue,
                unvalidatedLiteral: d.unvalidatedLiteral
            )
        )
        return Self(entries: Array(entries.dropLast()) + [updated])
    }

    public func set<V: CSSValue>(
        _ variable: CSSVariable<V>,
        _ value: V,
        fileID: String = #fileID,
        line: Int = #line
    ) -> Self {
        let colorVal = value as? CSSColor
        let unvalidated: String? =
            if case .raw(let text, _) = colorVal {
                text
            } else if case .raw(let text, _) = (value as? CSSLength) {
                text
            } else {
                nil
            }
        return appending(
            .declaration(
                CSSDeclaration(
                    property: variable.name.rawValue,
                    value: value.cssText,
                    sourceLocation: variable.name.sourceLocation ?? CSSSourceLocation(fileID: fileID, line: line),
                    colorValue: colorVal,
                    unvalidatedLiteral: unvalidated
                )
            )
        )
    }

    public static func set<V: CSSValue>(
        _ variable: CSSVariable<V>,
        _ value: V,
        fileID: String = #fileID,
        line: Int = #line
    ) -> Self {
        Self().set(variable, value, fileID: fileID, line: line)
    }

    public func custom(_ property: String, _ value: String, fileID: String = #fileID, line: Int = #line) -> Self {
        appending(
            .declaration(
                CSSDeclaration(
                    property: property,
                    value: value,
                    sourceLocation: CSSSourceLocation(fileID: fileID, line: line),
                    unvalidatedLiteral: value
                )
            )
        )
    }

    public static func custom(_ property: String, _ value: String, fileID: String = #fileID, line: Int = #line) -> Self
    {
        Self().custom(property, value, fileID: fileID, line: line)
    }
}
