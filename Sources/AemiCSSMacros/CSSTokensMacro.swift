public import SwiftSyntax
internal import SwiftSyntaxBuilder
public import SwiftSyntaxMacros

/// Implements `@CSSTokens("card", "row-meta")`: validates CSS class identifiers at compile time
/// and synthesizes typed `AemiCSS.CSSClass` static properties.
public struct CSSTokensMacro: MemberMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) -> [DeclSyntax] {
        guard case .argumentList(let args) = node.arguments, !args.isEmpty else {
            CSSMacroSupport.emitError(
                id: "cssTokens.empty",
                message: "@CSSTokens requires at least one CSS class name literal",
                at: node,
                in: context
            )
            return []
        }

        let access = CSSMacroSupport.accessPrefix(of: declaration)
        var members: [DeclSyntax] = []
        var propNames: [String] = []
        var seen: Set<String> = []

        for arg in args {
            guard let rawName = CSSMacroSupport.staticStringLiteral(from: arg.expression) else {
                CSSMacroSupport.emitError(
                    id: "cssTokens.literal",
                    message: "@CSSTokens arguments must be plain string literals",
                    at: arg,
                    in: context
                )
                continue
            }
            guard CSSMacroSupport.isValidCSSIdent(rawName) else {
                CSSMacroSupport.emitError(
                    id: "cssTokens.invalidIdent",
                    message: "'\(rawName)' is not a valid CSS class identifier",
                    at: arg,
                    in: context
                )
                continue
            }
            let propName = camelCase(rawName)
            guard seen.insert(propName).inserted else { continue }
            propNames.append(propName)
            members.append("\(raw: access)static let \(raw: propName) = AemiCSS.CSSClass(\"\(raw: rawName)\")")
        }
        if !propNames.isEmpty {
            let listLiteral = propNames.joined(separator: ", ")
            members.append("\(raw: access)static let allTokens: [AemiCSS.CSSClass] = [\(raw: listLiteral)]")
        }
        return members
    }

    private static func camelCase(_ raw: String) -> String {
        let parts = raw.split { $0 == "-" || $0 == "_" }
        guard let first = parts.first else { return raw }
        let rest = parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return ([first.lowercased()] + rest).joined()
    }
}
