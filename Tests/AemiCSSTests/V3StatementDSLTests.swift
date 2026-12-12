import AemiCSS
import AemiCSSLinter
import Testing

@Suite("AemiCSS v3 · Statement DSL, Postfix Units, Safe Calc & Keyframes")
struct V3StatementDSLTests {
    @Test("calc(.zero - len) emits valid 0px, unary negation works, and CSSVariable arithmetic flattens")
    func safeCalcAndVariableArithmetic() {
        let space3 = CSSVariable<CSSLength>("--space-3")
        let space5 = CSSVariable<CSSLength>("--space-5")

        #expect((CSSLength.zero - 0.55.rem).cssText == "calc(0px - .55rem)")
        #expect((-0.55.rem).cssText == "-.55rem")
        #expect((-space5).cssText == "calc(var(--space-5) * -1)")
        #expect((7.5.rem + space5 - space3).cssText == "calc(7.5rem + var(--space-5) - var(--space-3))")
        #expect((100.pct + 1.1.rem).cssText == "calc(100% + 1.1rem)")
        #expect((2 * (space5 - space3)).cssText == "calc((var(--space-5) - var(--space-3)) * 2)")
        #expect(140.ms.cssText == "140ms")
        #expect(0.5.s.cssText == ".5s")
    }

    @Test("Statement-based StyleSheet, native for-in loops, Keyframes, and typed modern properties serialize cleanly")
    func statementDSLAndKeyframes() {
        let fg = CSSVariable<CSSColor>("--fg")
        let surface = CSSVariable<CSSColor>("--surface")
        let ruleColor = CSSVariable<CSSColor>("--rule")
        let space3 = CSSVariable<CSSLength>("--space-3")
        let card = CSSClass("card")
        let langs: [(String, String)] = [("swift", "#F05138"), ("shell", "#89e051")]

        let sheet = StyleSheet {
            LayerOrder(.tokens, .components, .overrides)
            Keyframes("es-stroke-out") {
                From { opacity(1) }
                At(50.pct) { opacity(0.5) }
                To { opacity(0) }
            }
            Layer(.components) {
                Rule(card) {
                    display(.grid)
                    alignSelf(.center)
                    justifySelf(.start)
                    padding(0.42.rem, 0.55.rem)
                    margin(.inline, -0.55.rem)
                    gap(.column, space3)
                    color(fg)
                    background(surface)
                    border(1.px, .solid, ruleColor)
                    borderStyle(.dashed)
                    borderTopLeftRadius(999.px)
                    boxDecorationBreak(.clone)
                    animation("es-stroke-out linear both")
                    animationTimeline("scroll(root)")
                    animationRange("0px 44px")
                    Hover {
                        borderStyle(.solid)
                        transform(.scaleX(-1))
                    }
                    Media(.raw("(prefers-reduced-motion:reduce)")) {
                        transitionNone()
                    }
                }
            }
            Layer(.overrides) {
                for (lang, hex) in langs {
                    Rule(CSSClass("lang-\(lang)")) {
                        background(.literal(hex))
                        flexGrow(1)
                    }
                }
            }
        }

        let css = CSSSerializer.serialize(sheet.flattened())
        #expect(css.contains("@keyframes es-stroke-out{from{opacity:1}50%{opacity:.5}to{opacity:0}}"))
        #expect(css.contains("padding:.42rem .55rem"))
        #expect(css.contains("margin-inline:-.55rem"))
        #expect(css.contains("column-gap:var(--space-3)"))
        #expect(css.contains("align-self:center"))
        #expect(css.contains("justify-self:start"))
        #expect(css.contains("border-style:dashed"))
        #expect(css.contains("border-top-left-radius:999px"))
        #expect(css.contains("box-decoration-break:clone"))
        #expect(css.contains("animation-timeline:scroll(root)"))
        #expect(css.contains("transform:scaleX(-1)"))
        #expect(css.contains("transition:none"))
        #expect(css.contains(".lang-swift{background:#F05138;flex-grow:1}"))
        #expect(css.contains(".lang-shell{background:#89e051;flex-grow:1}"))
    }

    @Test("Typed borderCollapse, grid repeat(autoFit/autoFill/count), and two-value logical margin/padding")
    func tableGridRepeatAndLogicalPairSpacing() {
        let sheet = StyleSheet {
            Rule(.element("table")) {
                borderCollapse(.collapse)
                margin(.block, .zero, 0.5.rem)
                padding(.inline, 1.rem, 1.rem)
            }
            Rule(CSSClass("grid-auto-fit")) {
                gridTemplateColumns(.repeat(.autoFit, .minmax(15.rem, 1.fr)))
                padding(.block, 0.5.rem, 1.25.rem)
            }
            Rule(CSSClass("grid-auto-fill")) {
                gridTemplateColumns(.repeat(.autoFill, .minmax(10.rem, 1.fr)))
                margin(.inline, 0.5.rem, 0.5.rem)
            }
            Rule(CSSClass("grid-fixed")) {
                gridTemplateColumns(.repeat(.count(3), .length(1.fr)))
                borderCollapse(.separate)
            }
        }
        let css = CSSSerializer.serialize(sheet.flattened())
        #expect(css.contains("table{border-collapse:collapse;margin-block:0 .5rem;padding-inline:1rem}"))
        #expect(
            css.contains(
                ".grid-auto-fit{grid-template-columns:repeat(auto-fit,minmax(15rem,1fr));padding-block:.5rem 1.25rem}"
            )
        )
        #expect(
            css.contains(
                ".grid-auto-fill{grid-template-columns:repeat(auto-fill,minmax(10rem,1fr));margin-inline:.5rem}"
            )
        )
        #expect(css.contains(".grid-fixed{grid-template-columns:repeat(3,1fr);border-collapse:separate}"))
        #expect(W3CCSSValidator.validate(css).isEmpty)
    }

    @Test("Chainable left-associative selector combinators avoid operator precedence traps")
    func chainableSelectors() {
        let nav = CSSClass("nav")
        let link = CSSSelector.class(nav).child(.element("ul")).descendant(.element("a")).hover
        let css = CSSSerializer.serialize(StyleSheet { Rule(link) { opacity(1) } }.flattened())
        #expect(css == ".nav>ul a:hover{opacity:1}")
    }

    @Test(
        "Ergonomic DSL helpers: appearance, aspectRatio, border(.none), unitless lineHeight, Active, Disabled, Media(.dark) & CSSVariable<Int>"
    )
    func ergonomicDSLHelpers() {
        let cols = CSSVariable<Int>("--tq-cols")
        let tile = CSSClass("tile")
        let sheet = StyleSheet {
            Rule(tile) {
                set(cols, 4)
                appearance(.none)
                aspectRatio(1, 1)
                border(.none)
                lineHeight(1.0)
                Active { opacity(0.85) }
                Disabled { cursor(.notAllowed) }
            }
            Media(.dark) {
                Rule(tile) { lineHeight(1) }
            }
        }
        let css = CSSSerializer.serialize(sheet.flattened())
        #expect(css.contains("--tq-cols:4"))
        #expect(css.contains("appearance:none"))
        #expect(css.contains("aspect-ratio:1/1"))
        #expect(css.contains("border:none"))
        #expect(css.contains("line-height:1"))
        #expect(css.contains(".tile:active{opacity:.85}"))
        #expect(css.contains(".tile:disabled{cursor:not-allowed}"))
        #expect(css.contains("@media (prefers-color-scheme:dark)"))
    }
}
