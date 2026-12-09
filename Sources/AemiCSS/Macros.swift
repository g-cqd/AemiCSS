/// Validates a CSS hex color literal at compile time (`#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`)
/// and expands directly into a strongly typed ``CSSColor``.
@freestanding(expression)
public macro cssColor(_ hex: String) -> CSSColor = #externalMacro(module: "AemiCSSMacros", type: "CSSColorMacro")

/// Validates a CSS length literal at compile time (e.g. `"1.5rem"`, `"8px"`, `"0"`)
/// and expands directly into a strongly typed ``CSSLength``.
@freestanding(expression)
public macro cssLength(_ length: String) -> CSSLength = #externalMacro(module: "AemiCSSMacros", type: "CSSLengthMacro")

/// Validates a CSS custom property identifier at compile time (e.g. `"--fg"`).
@freestanding(expression)
public macro cssVar(_ name: String) -> CSSVariableName = #externalMacro(module: "AemiCSSMacros", type: "CSSVarMacro")

/// Validates CSS class names at compile time and synthesizes typed `static let` ``CSSClass`` members.
@attached(member, names: arbitrary)
public macro CSSTokens(_ names: String...) = #externalMacro(module: "AemiCSSMacros", type: "CSSTokensMacro")
