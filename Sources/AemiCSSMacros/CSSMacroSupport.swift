internal import AemiMacroSupport
internal import SwiftDiagnostics
internal import SwiftSyntax
internal import SwiftSyntaxBuilder
internal import SwiftSyntaxMacros

struct LiteralMacroSpec {
    let diagnosticID: String
    let exampleLiteral: String
    let fallbackExpr: ExprSyntax
}

enum LiteralValidationResult {
    case valid(ExprSyntax)
    case invalid(id: String, message: String)
}

protocol ValidatedStringExpressionMacro: ExpressionMacro {
    static var spec: LiteralMacroSpec { get }
    static func validate(_ text: String) -> LiteralValidationResult
}

extension ValidatedStringExpressionMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) -> ExprSyntax {
        guard
            let arg = node.arguments.first?.expression,
            let raw = CSSMacroSupport.staticStringLiteral(from: arg)
        else {
            CSSMacroSupport.emitError(
                id: spec.diagnosticID,
                message: "Macro requires a single static string literal (e.g. \"\(spec.exampleLiteral)\")",
                at: node,
                in: context
            )
            return spec.fallbackExpr
        }
        let trimmed = CSSMacroSupport.trimASCIIWhitespace(raw)
        switch validate(trimmed) {
            case .valid(let expr):
                return expr
            case .invalid(let id, let message):
                CSSMacroSupport.emitError(id: id, message: message, at: arg, in: context)
                return spec.fallbackExpr
        }
    }
}

enum CSSMacroSupport {
    static func staticStringLiteral(from expr: ExprSyntax) -> String? {
        guard
            let literal = expr.as(StringLiteralExprSyntax.self),
            literal.segments.count == 1,
            case .stringSegment(let segment)? = literal.segments.first
        else {
            return nil
        }
        return segment.content.text
    }

    static func accessPrefix(of declaration: some DeclGroupSyntax) -> String {
        declaration.modifiers.contains { $0.name.tokenKind == .keyword(.public) } ? "public " : ""
    }

    static func emitError(
        id: String,
        message: String,
        at node: some SyntaxProtocol,
        in context: some MacroExpansionContext
    ) {
        context.diagnose(
            Diagnostic(
                node: Syntax(node),
                message: SimpleDiagnostic(
                    message: message,
                    diagnosticID: MessageID(domain: "AemiCSSMacros", id: id),
                    severity: .error
                )
            )
        )
    }

    static func trimASCIIWhitespace(_ raw: String) -> String {
        let start = raw.firstIndex { !$0.isWhitespace } ?? raw.endIndex
        let end = raw.lastIndex { !$0.isWhitespace }.map { raw.index(after: $0) } ?? start
        return start < end ? String(raw[start ..< end]) : ""
    }

    static func isValidCSSIdent(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first else { return false }
        let leadOK =
            (first.value >= 65 && first.value <= 90)
            || (first.value >= 97 && first.value <= 122)
            || first == "_" || first == "-"
        guard leadOK else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
                || (scalar.value >= 48 && scalar.value <= 57)
                || scalar == "_" || scalar == "-"
        }
    }
}
