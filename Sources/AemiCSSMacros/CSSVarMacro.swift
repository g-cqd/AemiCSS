internal import SwiftSyntax
internal import SwiftSyntaxBuilder

/// Implements `#cssVar("--fg")`: validates a CSS custom-property identifier at compile time.
public struct CSSVarMacro: ValidatedStringExpressionMacro {
    static var spec: LiteralMacroSpec {
        LiteralMacroSpec(
            diagnosticID: "cssVar.literal",
            exampleLiteral: "--fg",
            fallbackExpr: "AemiCSS.CSSVariableName(\"--invalid\")"
        )
    }

    static func validate(_ name: String) -> LiteralValidationResult {
        if !name.hasPrefix("--") || name.count <= 2 {
            return .invalid(
                id: "cssVar.prefix",
                message: "'\(name)' must begin with '--' followed by a CSS identifier"
            )
        }
        let body = String(name.dropFirst(2))
        if !CSSMacroSupport.isValidCSSIdent(body) {
            return .invalid(
                id: "cssVar.ident",
                message: "'\(name)' contains characters not allowed in a CSS custom property name"
            )
        }
        return .valid("AemiCSS.CSSVariableName(\"\(raw: name)\")")
    }
}
