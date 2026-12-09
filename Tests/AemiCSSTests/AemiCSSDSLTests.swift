internal import AemiCSS
internal import AemiColor
internal import Testing

@CSSTokens("card", "row-meta", "badge")
private enum DemoClasses {}

private enum DemoVars {
    static let bg = CSSVariable<CSSColor>(#cssVar("--bg"))
    static let fg = CSSVariable<CSSColor>(#cssVar("--fg"))
    static let faint = CSSVariable<CSSColor>(#cssVar("--faint"))
    static let hug = CSSVariable<CSSLength>(#cssVar("--hug"))
    static let capsule = CSSVariable<CSSLength>(#cssVar("--capsule"))
    static let cardR = CSSVariable<CSSLength>(#cssVar("--card-r"))
}

@Suite("AemiCSS · Typed Nested DSL, Macros & Serialization")
struct AemiCSSDSLTests {
    @Test("Compiles nested rules, pseudos, @supports, calc(), and macros into clean flat CSS")
    func nestedDSLAndMacros() {
        let sheet = StyleSheet {
            .layerOrder(.tokens, .components, .print)
                .layer(.tokens) {
                    .rule(.root) {
                        .colorScheme(.lightDark)
                            .set(DemoVars.bg, .lightDark(#cssColor("#fbfbfa"), #cssColor("#111110")))
                            .set(DemoVars.fg, .lightDark(#cssColor("#141414"), #cssColor("#ededeb")))
                            .set(DemoVars.faint, .lightDark(#cssColor("#a9a8a3"), #cssColor("#5f5e5a")))
                    }
                }
                .layer(.components) {
                    .rule(.class(DemoClasses.card)) {
                        .set(DemoVars.hug, #cssLength("8px"))
                            .set(DemoVars.capsule, #cssLength("4px"))
                            .set(DemoVars.cardR, .calc(.var(DemoVars.hug) + .var(DemoVars.capsule) / 2 + .px(1)))
                            .display(.flex)
                            .flexDirection(.column)
                            .padding(.rem(1), .rem(1), .var(DemoVars.hug))
                            .border(.px(1), .solid, .var(DemoVars.faint))
                            .borderRadius(.var(DemoVars.cardR))
                            .transition("border-color", .ms(140), .ease)

                            .hover {
                                .borderColor(.var(DemoVars.fg))
                            }
                            .supports(.supportsCornerShape(.squircle)) {
                                .cornerShape(.superellipse(1.65))
                                    .borderRadius(.calc(.var(DemoVars.cardR) * 1.28))
                            }
                    }
                }
                .layer(.print) {
                    .page {
                        .size(.a4)
                            .margin(.mm(13), .mm(14), .mm(13))
                    }
                }
        }

        let css = CSSSerializer.serialize(sheet)
        #expect(css.contains("@layer tokens,components,print;"))
        #expect(css.contains("--bg:light-dark(#fbfbfa,#111110)"))
        #expect(css.contains("--card-r:calc(var(--hug) + var(--capsule) / 2 + 1px)"))
        #expect(css.contains(".card:hover{border-color:var(--fg)}"))
        #expect(
            css.contains(
                "@supports (corner-shape: squircle){.card{corner-shape:superellipse(1.65);border-radius:calc(var(--card-r) * 1.28)}}"
            )
        )
        #expect(css.contains("@page{size:A4;margin:13mm 14mm}"))
    }

    @Test("Supports SwiftUI-style CSSEdge OptionSet and CSSAxis modifiers")
    func edgeAndAxisModifiers() {
        let sheet = StyleSheet {
            .rule(.class(DemoClasses.card)) {
                .padding(.blockStart, .rem(1))
                    .margin([.blockEnd, .inlineStart], .rem(0.5))
                    .inset(.inline, .zero)
                    .border(.blockStart, .px(1), .solid, #cssColor("#e5e4df"))
                    .overflow(.x, .auto)
                    .overflow(.y, .hidden)
                    .gap(.column, .rem(1))
                    .minSize(.block, .px(44))
                    .overscrollBehavior(.x, .none)
            }
        }
        let css = CSSSerializer.serialize(sheet)
        #expect(css.contains("padding-block-start:1rem"))
        #expect(css.contains("margin-block-end:.5rem"))
        #expect(css.contains("margin-inline-start:.5rem"))
        #expect(css.contains("inset-inline:0"))
        #expect(css.contains("border-block-start:1px solid #e5e4df"))
        #expect(css.contains("overflow-x:auto;overflow-y:hidden"))
        #expect(css.contains("column-gap:1rem"))
        #expect(css.contains("min-block-size:44px"))
        #expect(css.contains("overscroll-behavior-x:none"))
    }

    @Test("Bridges AemiColor RGB, OKLab, OKLCH and escapes </style breakouts")
    func colorBridgeAndStyleEscaping() {
        let rgb = RGB(red: 1, green: 1, blue: 1)
        let color = CSSColor.srgb(rgb)
        #expect(color.cssText == "#fff")

        let sheet = StyleSheet {
            .rule(.class(DemoClasses.badge)) {
                .content(.string("</style><script>alert(1)</script>"))
                    .color(.colorMix(in: .oklab, .srgb(RGB(white: 0.08)), 80, .srgb(RGB.white)))
            }
        }
        let css = CSSSerializer.serialize(sheet)
        #expect(!css.lowercased().contains("</style"))
        #expect(css.contains("<\\/style"))
        #expect(css.contains("color-mix(in oklab,#141414 80%,#fff)"))
    }
}
