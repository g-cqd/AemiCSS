internal import AemiCSS
internal import AemiCSSOptimizer
internal import AemiHTML
internal import Testing

@Suite("AemiCSSOptimizer · DOM Pruning, CSDG Factoring, Bundling & Compaction")
struct AemiCSSOptimizerTests {
    @Test("Pass 1: Prunes dead rules, unreachable custom properties, and unused @keyframes/@font-face")
    func domPruningAndVarReachability() throws {
        let css = """
            @font-face { font-family: "UsedFont"; src: url("/a.woff2") format("woff2"); }
            @font-face { font-family: "DeadFont"; src: url("/b.woff2") format("woff2"); }
            @keyframes usedAnim { from { opacity: 0; } to { opacity: 1; } }
            @keyframes deadAnim { from { opacity: 0; } to { opacity: 1; } }
            :root { --used-a: #111; --used-b: var(--used-a); --dead-var: #999; --font-sans: "UsedFont", sans-serif; }
            body { font-family: var(--font-sans); color: var(--used-b); animation: usedAnim 1s ease; }
            .live-card { display: flex; }
            .dead-card { display: grid; }
            """
        let html = "<!doctype html><html><body><div class=\"live-card\">Hi</div></body></html>"
        let out = try AemiCSSOptimizer.optimize(
            css,
            htmlPages: [(route: "/", html: Array(html.utf8))],
            options: CSSOptimizationOptions(bundling: .inlineOnly, compactClasses: false)
        )
        let emitted = out.perPageInlineCSS["/"] ?? ""
        #expect(emitted.contains(".live-card"))
        #expect(!emitted.contains(".dead-card"))
        #expect(emitted.contains("--used-a"))
        #expect(emitted.contains("--used-b"))
        #expect(!emitted.contains("--dead-var"))
        #expect(emitted.contains("UsedFont"))
        #expect(!emitted.contains("DeadFont"))
        #expect(emitted.contains("usedAnim"))
        #expect(!emitted.contains("deadAnim"))
        #expect(out.stats.prunedRuleCount == 1)
        #expect(out.stats.prunedVariableCount == 1)
    }

    @Test("Pass 2: Factors shared declarations across non-conflicting rules while respecting CSDG barriers")
    func cascadeSafeFactoring() {
        let a = CSSClass("box-a", preserveName: true)
        let b = CSSClass("box-b", preserveName: true)
        let c = CSSClass("box-c", preserveName: true)
        let sheet = StyleSheet {
            .layer(.components) {
                .rule(.class(a)) {
                    .display(.flex)
                        .flexDirection(.column)
                        .justifyContent(.spaceBetween)
                        .borderRadius(.px(12))
                        .color(#cssColor("#111111"))
                }
                .rule(.class(b)) {
                    .display(.flex)
                        .flexDirection(.column)
                        .justifyContent(.spaceBetween)
                        .borderRadius(.px(12))
                        .color(#cssColor("#222222"))
                }
                .rule(.class(c)) {
                    .display(.flex)
                        .flexDirection(.column)
                        .justifyContent(.spaceBetween)
                        .borderRadius(.px(12))
                        .color(#cssColor("#333333"))
                }
            }
        }
        let html =
            "<!doctype html><html><body><div class=\"box-a\"></div><div class=\"box-b\"></div><div class=\"box-c\"></div></body></html>"
        let doc = HTMLParser.parse(Array(html.utf8))
        let out = AemiCSSOptimizer.optimize(
            sheet,
            documents: [(route: "/", document: doc)],
            options: CSSOptimizationOptions(bundling: .inlineOnly, compactClasses: false)
        )
        let emitted = out.perPageInlineCSS["/"] ?? ""
        #expect(out.stats.factoredGroupCount >= 1)
        #expect(emitted.contains(".box-a,.box-b,.box-c{"))
    }

    @Test("CSDG soundness: refuses to merge across an intervening equal-specificity override on the same element")
    func csdgPreservesCascadeOrder() {
        let first = CSSClass("btn", preserveName: true)
        let second = CSSClass("primary", preserveName: true)
        let third = CSSClass("tertiary", preserveName: true)
        let sheet = StyleSheet {
            .layer(.components) {
                .rule(.class(first)) {
                    .color(#cssColor("#111111"))
                }
                .rule(.class(second)) {
                    .color(#cssColor("#ffffff"))
                }
                .rule(.class(third)) {
                    .color(#cssColor("#111111"))
                }
            }
        }
        // Element has BOTH .btn and .primary; moving .btn after .primary would break the override!
        let html = """
            <!doctype html><html><body>
              <a class="btn primary">Go</a>
              <a class="btn primary tertiary">Also</a>
            </body></html>
            """
        let doc = HTMLParser.parse(Array(html.utf8))
        let out = AemiCSSOptimizer.optimize(
            sheet,
            documents: [(route: "/", document: doc)],
            options: CSSOptimizationOptions(bundling: .inlineOnly, compactClasses: false)
        )
        let emitted = out.perPageInlineCSS["/"] ?? ""
        // .btn must remain strictly BEFORE .primary, and .tertiary must remain strictly AFTER .primary!
        let btnPos = emitted.firstRange(of: ".btn")?.lowerBound
        let priPos = emitted.firstRange(of: ".primary")?.lowerBound
        let terPos = emitted.firstRange(of: ".tertiary")?.lowerBound
        #expect(btnPos != nil && priPos != nil && terPos != nil)
        if let btnPos, let priPos, let terPos {
            #expect(btnPos < priPos)
            #expect(priPos < terPos)
        }
    }

    @Test("Pass 3 & 4: Splits shared vs per-page CSS and compacts classes in frequency order")
    func multiPageBundlingAndFrequencyCompaction() {
        let frequent = CSSClass("row")
        let rareA = CSSClass("hero-only")
        let rareB = CSSClass("cv-only")
        let sheet = StyleSheet {
            .layerOrder(.base, .components)
                .layer(.base) {
                    .rule(.element("body")) { .margin(.zero) }
                }
                .layer(.components) {
                    .rule(.class(frequent)) {
                        .display(.grid)
                            .gap(.rem(1))
                    }
                    .rule(.class(rareA)) {
                        .fontSize(.rem(2))
                            .maxWidth(.rem(40))
                    }
                    .rule(.class(rareB)) {
                        .fontSize(.rem(0.875))
                            .lineHeight(.unitless(1.4))
                    }
                }
        }
        let pages: [(route: String, document: HTMLDocument)] = [
            (
                "/",
                HTMLParser.parse(
                    Array(
                        "<html><body><div class=\"hero-only\"></div><div class=\"row\"></div><div class=\"row\"></div><div class=\"row\"></div></body></html>"
                            .utf8
                    )
                )
            ),
            (
                "/cv",
                HTMLParser.parse(
                    Array("<html><body><div class=\"cv-only\"></div><div class=\"row\"></div></body></html>".utf8)
                )
            ),
            ("/a", HTMLParser.parse(Array("<html><body><div class=\"row\"></div></body></html>".utf8))),
            ("/b", HTMLParser.parse(Array("<html><body><div class=\"row\"></div></body></html>".utf8))),
            ("/c", HTMLParser.parse(Array("<html><body><div class=\"row\"></div></body></html>".utf8)))
        ]
        let out = AemiCSSOptimizer.optimize(
            sheet,
            documents: pages,
            options: CSSOptimizationOptions(
                bundling: .expectedVisits(2.5, inlineAllThreshold: 0),
                compactClasses: true
            )
        )
        // Most frequent class (`row`) gets `"a"`.
        #expect(out.classMap[frequent] == "a")
        #expect(out.sharedCSS?.contains(".a{") == true)
        #expect(out.sharedHash?.count == 10)
        // Page-specific rules stay inline ONLY on their own routes!
        #expect(out.perPageInlineCSS["/"] != nil)
        #expect(out.perPageInlineCSS["/cv"] != nil)
        #expect(out.perPageInlineCSS["/a"] == nil)
    }

    @Test("preservedClasses and pruneUnusedRules=false retain dynamic JS/WASM rules in Pass 1 and Pass 3 inlineOnly")
    func preservedClassesAndNoPruneSurvivePass3InlineOnly() {
        let stat = CSSClass("static-box")
        let dynTile = CSSClass("tq-tile")
        let dynWon = CSSClass("tq-status-won")
        let unused = CSSClass("never-used")
        let sheet = StyleSheet {
            Rule(stat) { display(.grid) }
            Rule(dynTile) {
                appearance(.none)
                aspectRatio(1, 1)
                border(.none)
                Active { opacity(0.8) }
            }
            Rule(dynWon) { color(.hex("#16a34a")) }
            Rule(unused) { color(.hex("#dc2626")) }
        }
        let doc = HTMLParser.parse(Array("<html><body><div class=\"static-box\"></div></body></html>".utf8))

        // 1. preservedClasses keeps dynamic rules in .inlineOnly while pruning truly unused rules.
        let withPreserved = AemiCSSOptimizer.optimize(
            sheet,
            documents: [("/", doc)],
            options: CSSOptimizationOptions(
                pruneUnusedRules: true,
                bundling: .inlineOnly,
                compactClasses: true,
                preservedClasses: ["tq-tile", "tq-status-won"]
            )
        )
        let inline1 = withPreserved.perPageInlineCSS["/"] ?? ""
        #expect(inline1.contains(".tq-tile{"))
        #expect(inline1.contains(".tq-tile:active{"))
        #expect(inline1.contains(".tq-status-won{"))
        #expect(!inline1.contains("never-used"))

        // 2. pruneUnusedRules: false retains ALL rules in .inlineOnly even when absent from static HTML.
        let withoutPruning = AemiCSSOptimizer.optimize(
            sheet,
            documents: [("/", doc)],
            options: CSSOptimizationOptions(
                pruneUnusedRules: false,
                bundling: .inlineOnly,
                compactClasses: false
            )
        )
        let inline2 = withoutPruning.perPageInlineCSS["/"] ?? ""
        #expect(inline2.contains(".tq-tile{"))
        #expect(inline2.contains(".never-used{"))
    }
}
