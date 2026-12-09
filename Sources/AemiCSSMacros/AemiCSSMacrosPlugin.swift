internal import SwiftCompilerPlugin
internal import SwiftSyntaxMacros

@main
struct AemiCSSMacrosPlugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [
        CSSColorMacro.self,
        CSSLengthMacro.self,
        CSSVarMacro.self,
        CSSTokensMacro.self
    ]
}
