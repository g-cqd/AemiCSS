internal import SwiftSyntax
internal import SwiftSyntaxBuilder

/// Implements `#cssColor("#141414")`: validates a CSS hex color literal at compile time.
public struct CSSColorMacro: ValidatedStringExpressionMacro {
    static let spec = LiteralMacroSpec(
        diagnosticID: "cssColor.literal",
        exampleLiteral: "#141414",
        fallbackExpr: "AemiCSS.CSSColor.transparent"
    )

    static func validate(_ hex: String) -> LiteralValidationResult {
        guard hex.hasPrefix("#") else {
            return .invalid(id: "cssColor.prefix", message: "'\(hex)' must start with '#'")
        }
        let digits = hex.dropFirst()
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit) else {
            return .invalid(
                id: "cssColor.hex",
                message: "'\(hex)' is not a valid CSS hex color (#rgb, #rgba, #rrggbb, or #rrggbbaa)"
            )
        }
        return .valid("AemiCSS.CSSColor.validatedHex(\"\(raw: hex.lowercased())\")")
    }
}
