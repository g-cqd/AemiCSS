internal import SwiftSyntax
internal import SwiftSyntaxBuilder

/// Implements `#cssLength("1.5rem")`: validates a CSS length literal at compile time.
public struct CSSLengthMacro: ValidatedStringExpressionMacro {
    static let spec = LiteralMacroSpec(
        diagnosticID: "cssLength.literal",
        exampleLiteral: "1.5rem",
        fallbackExpr: "AemiCSS.CSSLength.zero"
    )

    private static let allowedUnits = Set(
        "px rem em ch ex vw vh dvw dvh svw svh vi vb cqi cqb cqw cqh % mm cm pt fr"
            .split(separator: " ").map(String.init)
    )

    static func validate(_ text: String) -> LiteralValidationResult {
        if text == "0" { return .valid("AemiCSS.CSSLength.zero") }
        let split =
            text.firstIndex { !($0.isASCII && ($0.isNumber || $0 == "." || $0 == "-" || $0 == "+")) } ?? text.endIndex
        let num = String(text[..<split])
        let unit = String(text[split...]).lowercased()
        guard Double(num) != nil, allowedUnits.contains(unit) else {
            return .invalid(
                id: "cssLength.syntax",
                message: "'\(text)' is not a valid CSS length literal (number + unit, or \"0\")"
            )
        }
        let caseName = unit == "%" ? "percent" : unit
        return .valid("AemiCSS.CSSLength.\(raw: caseName)(\(raw: num))")
    }
}
