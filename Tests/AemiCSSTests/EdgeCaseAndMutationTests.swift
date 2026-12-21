internal import AemiCSS
internal import AemiCSSOptimizer
internal import AemiCSSParser
internal import AemiColor
internal import AemiHTML
internal import Testing

@Suite("AemiCSS · Core Edge Cases, Optimizer & Parser Coverage")
struct EdgeCaseAndMutationTests {
    @Test("CSSColor resolves OKLab/OKLCH/4+8-digit hex/color-mix spaces and formats alpha")
    func colorResolutionAndFormatting() {
        let red = CSSColor.hex("#ff0000")
        let blue = CSSColor.hex("#0000ff")

        // color-mix in oklab (Cartesian) vs oklch (cylindrical hue) vs srgb produce distinct midpoints
        let mixOKLab = CSSColor.colorMix(in: .oklab, red, 50, blue).resolvedRGB()
        let mixOKLCH = CSSColor.colorMix(in: .oklch, red, 50, blue).resolvedRGB()
        let mixSRGB = CSSColor.colorMix(in: .srgb, red, 50, blue).resolvedRGB()
        #expect(mixOKLab != nil && mixOKLCH != nil && mixSRGB != nil)
        #expect(mixOKLab != mixOKLCH)
        if let lab = mixOKLab, let srgb = mixSRGB {
            #expect(abs(lab.green - srgb.green) > 0.01 || abs(lab.red - srgb.red) > 0.01)
        }

        // OKLab & OKLCH cssText with opaque (alpha >= 0.9999) and translucent (alpha < 1)
        let lab = OKLab(lightness: 0.6, a: 0.1, b: -0.05)
        let lch = OKLCH(lightness: 0.6, chroma: 0.12, hueDegrees: 180)
        #expect(!CSSColor.oklab(lab, alpha: 1.0).cssText.contains("/"))
        #expect(CSSColor.oklab(lab, alpha: 0.5).cssText.contains("/.5)"))
        #expect(!CSSColor.oklch(lch, alpha: 1.0).cssText.contains("/"))
        #expect(CSSColor.oklch(lch, alpha: 0.25).cssText.contains("/.25)"))

        // 4-digit (#rgba) and 8-digit (#rrggbbaa) hex parsing
        let hex4 = CSSColor.hex("#f0a8").resolvedRGB()
        let hex8 = CSSColor.hex("#ff00aa80").resolvedRGB()
        #expect(hex4 != nil && hex8 != nil)
        if let h4 = hex4, let h8 = hex8 {
            #expect(abs(h4.red - 1.0) < 0.01)
            #expect(abs(h4.green - 0.0) < 0.01)
            #expect(abs(h8.red - 1.0) < 0.01)
            #expect(abs(h8.blue - (170.0 / 255.0)) < 0.01)
        }
        #expect(CSSColor.hex("#12345").resolvedRGB() == nil)
    }

    @Test("CSSDeclaration, CSSEdge physical inset, CSSLayer, CSSLength zero units, CSSVariableName")
    func coreValueEdgeCases() {
        // CSSDeclaration cssText
        let normalDecl = CSSDeclaration(property: "color", value: "red", isImportant: false)
        let importantDecl = CSSDeclaration(property: "color", value: "red", isImportant: true)
        #expect(normalDecl.cssText == "color:red")
        #expect(importantDecl.cssText == "color:red!important")

        // CSSEdge physical inset vs margin
        let sheet = StyleSheet {
            .rule(.element("div")) {
                .inset(.top, .px(1))
                    .inset(.right, .px(2))
                    .inset(.bottom, .px(3))
                    .inset(.left, .px(4))
                    .margin(.top, .px(5))
                    .padding(.left, .px(6))
            }
        }
        let edgeCSS = CSSSerializer.serialize(sheet)
        #expect(edgeCSS.contains("top:1px;right:2px;bottom:3px;left:4px"))
        #expect(edgeCSS.contains("margin-top:5px"))
        #expect(edgeCSS.contains("padding-left:6px"))

        // CSSLayer Comparable (different ranks and equal rank tie-breaking)
        #expect(CSSLayer.reset < CSSLayer.components)
        #expect(!(CSSLayer.print < CSSLayer.base))
        #expect(CSSLayer.custom("alpha", rank: 50) < CSSLayer.custom("beta", rank: 50))
        #expect(!(CSSLayer.custom("beta", rank: 50) < CSSLayer.custom("alpha", rank: 50)))

        // CSSLength zero formatting: 0px -> "0", 0% -> "0%", 0fr -> "0fr"
        #expect(CSSLength.dimension(0, .px).cssText == "0")
        #expect(CSSLength.dimension(0, .percent).cssText == "0%")
        #expect(CSSLength.dimension(0, .fr).cssText == "0fr")

        // CSSVariableName.isValid rejects non-ASCII and punctuation
        #expect(CSSVariableName("--ok_1-a").isValid)
        #expect(!CSSVariableName("--bad!").isValid)
        #expect(!CSSVariableName("--café").isValid)
        #expect(!CSSVariableName("--").isValid)
    }

    @Test("CSSSelector specificity ordering, attribute escaping, raw estimation & StyleSheet deduplication")
    func selectorAndDeduplicationEdgeCases() {
        // CSSSpecificity Comparable across all 3 components
        #expect(CSSSpecificity(ids: 0, classes: 9, elements: 9) < CSSSpecificity(ids: 1, classes: 0, elements: 0))
        #expect(!(CSSSpecificity(ids: 2, classes: 0, elements: 0) < CSSSpecificity(ids: 1, classes: 9, elements: 9)))
        #expect(CSSSpecificity(ids: 1, classes: 1, elements: 9) < CSSSpecificity(ids: 1, classes: 2, elements: 0))
        #expect(CSSSpecificity(ids: 1, classes: 2, elements: 1) < CSSSpecificity(ids: 1, classes: 2, elements: 2))

        // Attribute rendering: simple ident (upper, lower, digits, -, _) vs quoted value
        let simpleAttr = CSSSelector.attribute(name: "data-k", equals: "Az09-_")
        let quotedAttr = CSSSelector.attribute(name: "data-k", equals: "has space")
        let bareAttr = CSSSelector.attribute(name: "disabled", equals: nil)
        #expect(simpleAttr.render() == "[data-k=Az09-_]")
        #expect(quotedAttr.render() == "[data-k=\"has space\"]")
        #expect(bareAttr.render() == "[disabled]")

        // Raw selector specificity estimation (#, ., [, :pseudo, ::pseudo-element, trailing :)
        let rawSpec = CSSSelector.raw("#hero .card[data-x]:hover::before:").specificity
        #expect(rawSpec == CSSSpecificity(ids: 1, classes: 4, elements: 1))

        // StyleSheet.deduplicate: normal replaced by later normal; !important preserved over normal; !important replaced by !important
        let dedupSheet = StyleSheet {
            .rule(.element("p")) {
                .color(#cssColor("#ff0000"))
                    .color(#cssColor("#0000ff"))
                    .important()
                    .color(#cssColor("#00ff00"))
                    .margin(.px(1))
                    .important()
                    .margin(.px(2))
                    .important()
            }
        }
        let flat = dedupSheet.flattened()
        #expect(flat.rules.count == 1)
        let decls = flat.rules[0].declarations
        #expect(decls.first(where: { $0.property == "color" })?.value == "#00f")
        #expect(decls.first(where: { $0.property == "color" })?.isImportant == true)
        #expect(decls.first(where: { $0.property == "margin" })?.value == "2px")
    }

    @Test("CSSSerializer pretty mode, adjacent layer grouping, and variable map rewriting")
    func serializerPrettyLayerAndVarRewrite() {
        let sheet = StyleSheet {
            .layer(.base) {
                .rule(.element("h1")) { .color(.raw("var(--brand)", nil)) }
                    .rule(.element("h2")) { .color(.raw("var(--brand)", nil)) }
            }
            .layer(.components) {
                .rule(.element("p")) { .set(CSSVariable<CSSColor>("--brand"), #cssColor("#111")) }
            }
        }
        let compact = CSSSerializer.serialize(sheet, variableMap: ["--brand": "--a"], pretty: false)
        let pretty = CSSSerializer.serialize(sheet, variableMap: ["--brand": "--a"], pretty: true)
        #expect(!compact.contains("\n"))
        #expect(pretty.contains("\n"))
        #expect(compact.contains("@layer base{h1{color:var(--a)}h2{color:var(--a)}}"))
        #expect(compact.contains("@layer components{p{--a:#111}}"))
    }

    @Test("DOMIndex matches IDs, attributes, combinators (> + ~ descendant), :root, and text siblings")
    func domIndexSelectorMatching() throws {
        let html = """
            <!doctype html>
            <html><body>
              <div id="hero" data-role="banner" data-empty="">
                text before
                <span class="first">A</span>
                <!-- comment between siblings -->
                <span class="second" data-flag>B</span>
                <em class="third">C</em>
              </div>
              <section><p class="nested">D</p></section>
            </body></html>
            """
        let doc = HTMLParser.parse(Array(html.utf8))
        let index = DOMIndex(document: doc)

        // ID, bare attribute, value attribute, non-matching value attribute
        #expect(index.matchedElements(for: .id("hero")).count == 1)
        #expect(index.matchedElements(for: .attribute(name: "data-flag", equals: nil)).count == 1)
        #expect(index.matchedElements(for: .attribute(name: "data-role", equals: "banner")).count == 1)
        #expect(index.matchedElements(for: .attribute(name: "data-role", equals: "other")).isEmpty)

        // Child (>), adjacent sibling (+), general sibling (~), descendant
        let childSel = try CSSSelectorParser.parse("#hero > .first")
        let nextSibSel = try CSSSelectorParser.parse(".first + .second")
        let badNextSib = try CSSSelectorParser.parse(".first + .third")
        let subSibSel = try CSSSelectorParser.parse(".first ~ .third")
        let descSel = try CSSSelectorParser.parse("body .nested")
        let rootSel = try CSSSelectorParser.parse(":root")
        let firstChild = try CSSSelectorParser.parse(".first:first-child")
        let lastChild = try CSSSelectorParser.parse(".third:last-child")
        let notFirst = try CSSSelectorParser.parse(".second:first-child")

        #expect(index.matchedElements(for: childSel).count == 1)
        #expect(index.matchedElements(for: nextSibSel).count == 1)
        #expect(index.matchedElements(for: badNextSib).isEmpty)
        #expect(index.matchedElements(for: subSibSel).count == 1)
        #expect(index.matchedElements(for: descSel).count == 1)
        #expect(index.matchedElements(for: rootSel).count == 1)
        #expect(index.matchedElements(for: firstChild).count == 1)
        #expect(index.matchedElements(for: lastChild).count == 1)
        #expect(index.matchedElements(for: notFirst).isEmpty)

        // Empty document has only synthetic html/head/body and no custom classes
        let emptyIndex = DOMIndex(document: HTMLParser.parse([]))
        #expect(emptyIndex.matchedElements(for: .class(CSSClass("missing"))).isEmpty)
    }

    @Test(
        "Optimizer covers compactVariables, sharedOnly, empty routes, single page, preserved rules, identical merges, and at-rule pruning"
    )
    func optimizerFullPipelineModes() throws {
        // Variable compaction + animation-name + direct font-family + preserved rule + selector list pruning
        let css = """
            @font-face { font-family: "DirectFont"; src: url("/d.woff2") format("woff2"); }
            @font-face { font-family: "UnusedFont"; src: url("/u.woff2") format("woff2"); }
            @keyframes namedAnim { from { opacity: 0; } to { opacity: 1; } }
            @keyframes unusedAnim { from { opacity: 0; } to { opacity: 1; } }
            :root { --alpha-color: #111; --beta-color: #222; }
            html { color: var(--alpha-color); }
            body { background: var(--alpha-color); border-color: var(--beta-color); font-family: "DirectFont", sans-serif; animation-name: namedAnim; }
            .only-a, .only-b { padding: 8px; }
            .same-1 { display: flex; gap: 4px; color: red; }
            .same-2 { display: flex; gap: 4px; color: red; }
            """
        let html =
            "<!doctype html><html><body><div class=\"only-a same-1\"></div><div class=\"same-2\"></div></body></html>"
        let doc = HTMLParser.parse(Array(html.utf8))
        var flat = try CSSParser.parse(css)
        // Add a preserved non-matching rule to exercise rule.preserved branch
        flat.rules.append(
            CSSFlatRule(
                selector: .class(CSSClass("kept-dynamic", preserveName: true)),
                declarations: [CSSDeclaration(property: "opacity", value: "0.5")],
                preserved: true
            )
        )

        // 1. compactVariables + expectedVisits on 1 page (forces inlineAll via pageCount == 1 even with threshold 0)
        let onePage = AemiCSSOptimizer.optimize(
            flat,
            documents: [(route: "/", document: doc)],
            options: CSSOptimizationOptions(
                bundling: .expectedVisits(2.5, inlineAllThreshold: 0),
                compactClasses: false,
                compactVariables: true
            )
        )
        #expect(onePage.sharedCSS == nil)
        let inline1 = onePage.perPageInlineCSS["/"] ?? ""
        #expect(onePage.variableMap["--alpha-color"] == "--a")
        #expect(onePage.variableMap["--beta-color"] == "--b")
        #expect(inline1.contains("DirectFont"))
        #expect(!inline1.contains("UnusedFont"))
        #expect(inline1.contains("namedAnim"))
        #expect(!inline1.contains("unusedAnim"))
        #expect(inline1.contains(".kept-dynamic"))
        #expect(inline1.contains(".only-a{"))
        #expect(!inline1.contains(".only-b"))
        #expect(inline1.contains(".same-1,.same-2{"))
        #expect(onePage.stats.factoredGroupCount >= 1)

        // 2. sharedOnly strategy (both non-empty and empty)
        let sharedOnly = AemiCSSOptimizer.optimize(
            flat,
            documents: [(route: "/", document: doc)],
            options: CSSOptimizationOptions(bundling: .sharedOnly, compactClasses: false)
        )
        #expect(sharedOnly.sharedCSS != nil)
        #expect(sharedOnly.sharedHash?.count == 10)
        #expect(sharedOnly.perPageInlineCSS.isEmpty)

        let emptyShared = AemiCSSOptimizer.optimize(
            FlattenedStyleSheet(),
            documents: [(route: "/", document: doc)],
            options: CSSOptimizationOptions(bundling: .sharedOnly, compactClasses: false)
        )
        #expect(emptyShared.sharedCSS == nil)
        #expect(emptyShared.sharedHash == nil)

        // 3. Empty routes (no HTML documents provided)
        let noRoutes = AemiCSSOptimizer.optimize(
            flat,
            documents: [],
            options: CSSOptimizationOptions(
                bundling: .expectedVisits(2.5, inlineAllThreshold: 0),
                compactClasses: false
            )
        )
        #expect(noRoutes.sharedCSS != nil)
        #expect(noRoutes.sharedHash != nil)

        let emptyNoRoutes = AemiCSSOptimizer.optimize(
            FlattenedStyleSheet(),
            documents: [],
            options: CSSOptimizationOptions(
                bundling: .expectedVisits(2.5, inlineAllThreshold: 0),
                compactClasses: false
            )
        )
        #expect(emptyNoRoutes.sharedCSS == nil)
        #expect(emptyNoRoutes.sharedHash == nil)

        // 4. Multi-page where all rules factor and recomputeIncidence runs
        let page2 = HTMLParser.parse(
            Array("<!doctype html><html><body><div class=\"only-b\"></div></body></html>".utf8)
        )
        let multi = AemiCSSOptimizer.optimize(
            flat,
            documents: [(route: "/", document: doc), (route: "/p2", document: page2)],
            options: CSSOptimizationOptions(
                bundling: .expectedVisits(2.5, inlineAllThreshold: 0),
                compactClasses: false
            )
        )
        #expect(multi.sharedCSS?.contains(".kept-dynamic") == true)
        #expect(multi.sharedCSS?.contains("html{") == true)
        #expect(multi.perPageInlineCSS["/"]?.contains(".same-1,.same-2") == true)
        #expect(multi.perPageInlineCSS["/p2"]?.contains(".same-1") != true)
    }

    @Test(
        "CSSParser, CSSSelectorParser & CSSTokenizer cover @container, @page pseudo, @font-face, escapes, combinators, and pseudos"
    )
    func parserAndTokenizerEdgeCases() throws {
        // @container with and without parens, @page :first, @font-face unquoted + single weight,
        // case-preserving custom properties vs lowercased standard props, nested unknown at-rule skipBalancedBlock
        let raw = """
            /* comment with * star and / slash inside */
            @unknown-at-rule foo { .inner { nested { x: 1; } } }
            @container (min-width: 30rem) { .c1 { COLOR: red; --MyCustom: 1px; } }
            @container sidebar (min-width: 20rem) { .c2 { display: block; } }
            @page :first { margin: 0; }
            @font-face {
              font-family: PlainSans;
              src: url("/p.woff2") format("woff2");
              font-weight: 700;
            }
            a[title="say \\"hi\\""], b[data-x='single \\'q\\''] { content: "x\\"y"; }
            """
        let flat = try CSSParser.parse(raw)
        #expect(flat.fontFaces.count == 1)
        #expect(flat.fontFaces[0].family == "PlainSans")
        #expect(flat.fontFaces[0].weight == .numeric(700))
        #expect(flat.pageRules.count == 1)
        #expect(flat.pageRules[0].pseudo == "first")

        // Verify rule after @unknown-at-rule was parsed cleanly (proving skipBalancedBlock matched nested braces)
        let c1 = flat.rules.first { $0.selector.render() == ".c1" }
        #expect(c1 != nil)
        #expect(c1?.conditions == [.container(name: nil, query: "min-width: 30rem")])
        #expect(c1?.declarations.contains(where: { $0.property == "color" }) == true)
        #expect(c1?.declarations.contains(where: { $0.property == "--MyCustom" }) == true)

        let c2 = flat.rules.first { $0.selector.render() == ".c2" }
        #expect(c2?.conditions == [.container(name: nil, query: "sidebar (min-width: 20rem)")])

        // Selector parser: combinators (> + ~), functional pseudos (:nth-child(2n+1), ::part(btn), :is(), :not()),
        // single-quoted attributes, escaped quotes in attribute strings, vendor/custom idents starting with '-'
        let s1 = try CSSSelectorParser.parse("ul > li + li ~ li:nth-child(2n+1)")
        #expect(s1.render() == "ul>li+li~li:nth-child(2n+1)")

        let s2 = try CSSSelectorParser.parse(":is(.a, .b):not(#x)::part(label)")
        #expect(s2.render() == ":is(.a,.b):not(#x)::part(label)")

        let s3 = try CSSSelectorParser.parse("div::before, p:hover")
        #expect(s3.render() == "div::before,p:hover")

        let s4 = try CSSSelectorParser.parse("[data-a='hello\\'world']")
        #expect(s4.render() == "[data-a=\"hello'world\"]")

        let s5 = try CSSSelectorParser.parse("a::-webkit-scrollbar, .-custom-cls, .--double, ._under")
        #expect(s5.render().contains("::-webkit-scrollbar"))
        #expect(s5.render().contains(".-custom-cls"))
        #expect(s5.render().contains(".--double"))

        // Tokenizer directly: hyphen-prefixed idents (-A, -a, -_, --x, lone -), escaped string, trailing backslash
        let toks = CSSTokenizer.tokenize("-Alpha -beta -_u --v -1 'a\\'b' \"unterminated\\")
        #expect(toks.contains(.ident("-Alpha")))
        #expect(toks.contains(.ident("-beta")))
        #expect(toks.contains(.ident("-_u")))
        #expect(toks.contains(.ident("--v")))
        #expect(toks.contains(.string("a'b")))
    }

    @Test("CSSSerializer escapes @font-face family, url, and format strings against CSS injection (CWE-116)")
    func fontFaceEscapesQuotesAndBackslashes() {
        let sheet = StyleSheet {
            .fontFace(
                family: #"Evil"; } body { background: url("https://attacker.test"#,
                url: #"https://cdn.test/a.woff2") } body { color: red; /*"#,
                format: #"woff2"); } *" "#
            )
        }
        let css = CSSSerializer.serialize(sheet)
        // Quotes inside family/url/format must be backslash-escaped so they cannot break out of strings.
        #expect(css.contains(#"font-family:"Evil\"; } body { background: url(\"https://attacker.test""#))
        #expect(css.contains(#"url("https://cdn.test/a.woff2\") } body { color: red; /*")"#))
        #expect(css.contains(#"format("woff2\"); } *\" ")"#))

        // Direct unit coverage of every CSSSerializer.escapeCSSString control/escape branch (kills all litmus mutants).
        #expect(CSSSerializer.escapeCSSString("") == "")
        #expect(CSSSerializer.escapeCSSString("plain") == "plain")
        #expect(CSSSerializer.escapeCSSString("a\0b") == "a\u{FFFD}b")
        #expect(CSSSerializer.escapeCSSString(#"a"b"#) == #"a\"b"#)
        #expect(CSSSerializer.escapeCSSString(#"a\b"#) == #"a\\b"#)
        #expect(CSSSerializer.escapeCSSString("a\nb") == #"a\a b"#)
        #expect(CSSSerializer.escapeCSSString("a\u{0C}b") == #"a\c b"#)
        #expect(CSSSerializer.escapeCSSString("a\rb") == #"a\d b"#)
        #expect(CSSSerializer.escapeCSSString("\0\"\\\n\u{0C}\r") == "\u{FFFD}\\\"\\\\\\a \\c \\d ")
    }
}
