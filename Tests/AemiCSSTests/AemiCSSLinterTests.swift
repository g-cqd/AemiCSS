internal import AemiCSS
internal import AemiCSSLinter
internal import Testing

@Suite("AemiCSSLinter · Validation & Contrast")
struct AemiCSSLinterTests {
    @Test("Flags malformed string-expressible colors, lengths, raw selectors, and undefined vars with #fileID/#line")
    func catchesMalformedValues() {
        let missing = CSSVariable<CSSColor>("--never-defined")
        let sheet = StyleSheet {
            .rule(.raw("..broken[[[")) {
                .color(.literal("#zzzz"))
                    .width(.literal("14bananas"))
                    .background(.var(missing))
            }
        }
        let diags = AemiCSSLinter.lint(sheet)
        let ids = Set(diags.map(\.ruleID))
        #expect(ids.contains("css.malformedSelector"))
        #expect(ids.contains("css.invalidColor"))
        #expect(ids.contains("css.invalidLength"))
        #expect(ids.contains("css.undefinedVar"))
        #expect(diags.allSatisfy { $0.location != nil })
    }

    @Test("Audits WCAG 2.1 contrast in both light and dark modes via AemiColor")
    func contrastAudit() {
        let bg = CSSVariable<CSSColor>("--bg")
        let fg = CSSVariable<CSSColor>("--fg")
        let lowContrastSheet = StyleSheet {
            .rule(.root) {
                .set(bg, .lightDark(#cssColor("#ffffff"), #cssColor("#111110")))
                    .set(fg, .lightDark(#cssColor("#dddddd"), #cssColor("#ededeb")))
            }
        }
        let diags = AemiCSSLinter.lint(lowContrastSheet)
        #expect(diags.contains { $0.ruleID == "css.lowContrast" && $0.message.contains("light mode") })
        #expect(!diags.contains { $0.ruleID == "css.lowContrast" && $0.message.contains("dark mode") })
    }
}
