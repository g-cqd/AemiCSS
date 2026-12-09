import AemiCSS
import AemiCSSLinter
import Testing

@Suite("W3C CSS Conformance")
struct W3CCSSConformanceTests {
    @Test("Validates modern CSS Level 3 & 4 constructs cleanly")
    func modernCSSConformance() {
        let css = """
            @layer reset, tokens, base, overrides;
            @font-face{font-family:"Inter Web";src:url("/assets/fonts/Inter.woff2") format("woff2");font-display:swap}
            @layer tokens{:root{color-scheme:light dark;--bg:light-dark(#fbfbfa,#111110);--fg:light-dark(#141414,#ededeb)}}
            @layer base{body{background:var(--bg);color:var(--fg);container:page/inline-size}}
            @layer overrides{@container page (width < 34rem){.a{grid-template-columns:1fr}}@supports (corner-shape:squircle){.b{corner-shape:superellipse(1.65);border-radius:14px}}}
            @page{size:A4;margin:13mm 14mm 13mm}
            """
        let diagnostics = W3CCSSValidator.validate(css)
        #expect(diagnostics.isEmpty, "Unexpected diagnostics: \(diagnostics)")
    }

    @Test("Rejects unbalanced braces, parens, strings, and comments")
    func rejectsLexicalErrors() {
        #expect(W3CCSSValidator.validate(".a{color:red").contains { $0.ruleID == "w3c.css.unbalancedBrace" })
        #expect(W3CCSSValidator.validate(".a{color:rgb(1,2,3}").contains { $0.ruleID == "w3c.css.unbalancedParen" })
        #expect(
            W3CCSSValidator.validate(".a{content:\"unterminated}").contains { $0.ruleID == "w3c.css.unclosedString" }
        )
        #expect(
            W3CCSSValidator.validate("/* unclosed .a{color:red}").contains { $0.ruleID == "w3c.css.unclosedComment" }
        )
    }

    @Test("Rejects unknown CSS at-rules and malformed custom properties")
    func rejectsUnknownAtRulesAndBadProps() {
        #expect(W3CCSSValidator.validate("@bogus{.a{color:red}}").contains { $0.ruleID == "w3c.css.unknownAtRule" })
        #expect(W3CCSSValidator.validate(".a{color:notacolor}").contains { $0.ruleID == "w3c.css.invalidColor" })
    }

    @Test("Typed StyleSheet serialized output passes W3C validator with zero errors")
    func typedStyleSheetPassesW3C() {
        let card = CSSClass("card")
        let sheet = StyleSheet {
            .layerOrder(.reset, .tokens, .overrides)
                .layer(.tokens) {
                    .rule(.root) {
                        .colorScheme(.lightDark)
                            .set(
                                CSSVariable<CSSColor>(#cssVar("--fg")),
                                .lightDark(#cssColor("#141414"), #cssColor("#ededeb"))
                            )
                    }
                }
                .layer(.overrides) {
                    .rule(.class(card)) {
                        .padding(.block, .rem(1))
                            .margin(.blockStart, .rem(0.5))
                            .border(.blockStart, .px(1), .solid, #cssColor("#e5e4df"))
                            .minSize(.block, .px(44))
                            .overflow(.x, .auto)
                            .gap(.column, .rem(1))
                    }
                }
        }
        let css = CSSSerializer.serialize(sheet.flattened())
        let diagnostics = W3CCSSValidator.validate(css)
        #expect(diagnostics.isEmpty, "Serialized CSS failed W3C validation: \(diagnostics)\nCSS: \(css)")
    }
}
