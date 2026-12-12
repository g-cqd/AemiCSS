import AemiCSS
import AemiCSSLinter
import AemiCSSOptimizer
import AemiCSSParser
import AemiColor
import AemiHTML
import AemiTestKit
import Foundation
import Testing

@Suite("Differential CSS Cascade Level 4 Fuzz Oracle & Soundness Guarantees")
struct DifferentialCascadeOracleTests {
    /// Reference W3C CSS Cascade Level 4 evaluator:
    /// Computes the exact winning value of every `(elementIndex, longhandProperty)` on a page
    /// across an ordered list of stylesheets (e.g. `[original]` vs. `[sharedCSS, perPageInlineCSS]`).
    private struct CascadeKey: Comparable {
        let isImportant: Bool
        let layerPriority: Int
        let specificity: CSSSpecificity
        let order: Int

        static func < (lhs: Self, rhs: Self) -> Bool {
            if lhs.isImportant != rhs.isImportant { return !lhs.isImportant && rhs.isImportant }
            if lhs.layerPriority != rhs.layerPriority { return lhs.layerPriority < rhs.layerPriority }
            if lhs.specificity != rhs.specificity { return lhs.specificity < rhs.specificity }
            return lhs.order < rhs.order
        }
    }

    private static func evaluateComputedStyles(
        sheets: [FlattenedStyleSheet],
        document: HTMLDocument
    ) -> [[String: String]] {
        let dom = DOMIndex(document: document)
        var result = [[String: String]](repeating: [:], count: dom.elements.count)
        var winningKeys = [[String: CascadeKey]](repeating: [:], count: dom.elements.count)

        // Build global layer ordering table across sheets (first appearance establishes layer order).
        var layerRanks: [String: Int] = [:]
        for sheet in sheets {
            for layer in sheet.layerOrder where layerRanks[layer.name] == nil {
                layerRanks[layer.name] = layerRanks.count
            }
            for rule in sheet.rules {
                if let name = rule.layer?.name, layerRanks[name] == nil {
                    layerRanks[name] = layerRanks.count
                }
            }
        }
        let totalLayers = layerRanks.count

        var orderCounter = 0
        for sheet in sheets {
            for rule in sheet.rules {
                let layerRank: Int? = rule.layer.flatMap { layerRanks[$0.name] }
                for singleSel in rule.selector.flattenedList {
                    let spec = singleSel.specificity
                    let matched = dom.matchedElements(for: singleSel)
                    guard !matched.isEmpty else { continue }
                    for decl in rule.declarations {
                        orderCounter += 1
                        let priority: Int
                        if decl.isImportant {
                            // CSS Cascade Level 4: !important reverses @layer order; unlayered loses to layered !important.
                            priority = layerRank.map { totalLayers - $0 } ?? 0
                        } else {
                            // Normal: unlayered beats all declared @layers; later layers beat earlier layers.
                            priority = layerRank ?? (totalLayers + 1)
                        }
                        let key = CascadeKey(
                            isImportant: decl.isImportant,
                            layerPriority: priority,
                            specificity: spec,
                            order: orderCounter
                        )
                        for (lh, val) in expandLonghands(decl) {
                            for elemIdx in matched {
                                if let existing = winningKeys[elemIdx][lh], key < existing {
                                    continue
                                }
                                winningKeys[elemIdx][lh] = key
                                result[elemIdx][lh] = val
                            }
                        }
                    }
                }
            }
        }
        return result
    }

    private static func expandLonghands(_ decl: CSSDeclaration) -> [(String, String)] {
        let parts = decl.value.split(separator: " ").map(String.init)
        switch decl.property {
            case "margin", "padding":
                let prefix = decl.property
                let t = parts[0]
                let r = parts.count > 1 ? parts[1] : t
                let b = parts.count > 2 ? parts[2] : t
                let l = parts.count > 3 ? parts[3] : r
                return [
                    ("\(prefix)-top", t), ("\(prefix)-right", r),
                    ("\(prefix)-bottom", b), ("\(prefix)-left", l)
                ]
            case "margin-block", "padding-block", "margin-inline", "padding-inline":
                let s = parts[0]
                let e = parts.count > 1 ? parts[1] : s
                return [("\(decl.property)-start", s), ("\(decl.property)-end", e)]
            default:
                return [(decl.property, decl.value)]
        }
    }

    /// Rewrites HTML `class="..."` attributes using `classMap` identically to page emission.
    private static func rewriteHTMLClasses(_ html: String, classMap: [CSSClass: String]) -> String {
        guard !classMap.isEmpty else { return html }
        var nameMap: [String: String] = [:]
        for (cls, short) in classMap { nameMap[cls.name] = short }
        var out = html
        // Simple token replacement inside class="..." for our synthetic fuzz HTML.
        for (orig, short) in nameMap.sorted(by: { $0.key.count > $1.key.count }) {
            out = out.replacingOccurrences(of: "\"\(orig)\"", with: "\"\(short)\"")
            out = out.replacingOccurrences(of: "\"\(orig) ", with: "\"\(short) ")
            out = out.replacingOccurrences(of: " \(orig)\"", with: " \(short)\"")
            out = out.replacingOccurrences(of: " \(orig) ", with: " \(short) ")
        }
        return out
    }

    @Test("MultiPageBundler Picard min-cut prevents cascade inversion when earlier inline rule precedes shared rule")
    func multiPageBundlerPreservesCascadeOrder() throws {
        // Page 0 has `.a` and `.b`; Pages 1..3 have `.b` only.
        // Rule 0 (`.a { color: red }`) precedes Rule 1 (`.b { color: blue }`) in the SAME layer & specificity!
        // Element `<div class="a b">` on Page 0 MUST compute `color: blue` (Rule 1 wins).
        // Naive bundling puts Rule 1 in shared.css and Rule 0 in per-page <style> AFTER shared.css,
        // illegally flipping `<div class="a b">` to `color: red`! Picard min-cut MUST prevent that!
        let a = CSSClass("only-page-zero-alpha")
        let b = CSSClass("shared-all-pages-beta")
        let flat = FlattenedStyleSheet(
            layerOrder: [.components],
            rules: [
                CSSFlatRule(
                    layer: .components,
                    selector: .class(a),
                    declarations: [CSSDeclaration(property: "color", value: "red")]
                ),
                CSSFlatRule(
                    layer: .components,
                    selector: .class(b),
                    declarations: [CSSDeclaration(property: "color", value: "blue")]
                )
            ]
        )

        let p0 =
            "<!doctype html><html><body><div class=\"only-page-zero-alpha shared-all-pages-beta\"></div></body></html>"
        let pOther = "<!doctype html><html><body><div class=\"shared-all-pages-beta\"></div></body></html>"
        let pages: [(String, String)] = [("/0", p0), ("/1", pOther), ("/2", pOther), ("/3", pOther)]
        let docs = pages.map { ($0.0, HTMLParser.parse(Array($0.1.utf8))) }

        let opts = CSSOptimizationOptions(
            factorDeclarations: false,
            bundling: .expectedVisits(2.5, inlineAllThreshold: 0),
            compactClasses: false
        )
        let opt = AemiCSSOptimizer.optimize(flat, documents: docs, options: opts)

        // Evaluate Page 0 before vs after ([sharedCSS, perPageInline]).
        let before = Self.evaluateComputedStyles(sheets: [flat], document: docs[0].1)
        var afterSheets: [FlattenedStyleSheet] = []
        if let shared = opt.sharedCSS { afterSheets.append(try CSSParser.parse(shared)) }
        if let inline = opt.perPageInlineCSS["/0"] { afterSheets.append(try CSSParser.parse(inline)) }
        let after = Self.evaluateComputedStyles(sheets: afterSheets, document: docs[0].1)

        #expect(before == after)
        let divIdx = DOMIndex(document: docs[0].1).elements.firstIndex { $0.tag == "div" }!
        #expect(after[divIdx]["color"] == "blue")
    }

    @Test("CSSPruner preserves custom properties referenced only in @keyframes and inline HTML style attributes")
    func prunerPreservesKeyframesAndInlineStyleVars() {
        let flat = FlattenedStyleSheet(
            layerOrder: [.tokens, .components],
            keyframes: [
                CSSKeyframes(
                    name: "fade-in",
                    stops: [
                        CSSKeyframes.Stop(
                            "from",
                            declarations: [CSSDeclaration(property: "opacity", value: "var(--kf-only)")]
                        )
                    ]
                ),
                CSSKeyframes(
                    name: "fade",
                    stops: [CSSKeyframes.Stop("from", declarations: [CSSDeclaration(property: "opacity", value: "0")])]
                )
            ],
            rules: [
                CSSFlatRule(
                    layer: .tokens,
                    selector: .root,
                    declarations: [
                        CSSDeclaration(property: "--kf-only", value: "0.2"),
                        CSSDeclaration(property: "--inline-only", value: "#123456"),
                        CSSDeclaration(property: "--truly-dead", value: "99px")
                    ]
                ),
                CSSFlatRule(
                    layer: .components,
                    selector: .class(CSSClass("box")),
                    declarations: [CSSDeclaration(property: "animation", value: "fade-in 0.3s ease")]
                )
            ]
        )
        let html =
            "<!doctype html><html><body><div class=\"box\" style=\"color:var(--inline-only)\"></div></body></html>"
        let doc = HTMLParser.parse(Array(html.utf8))
        let opt = AemiCSSOptimizer.optimize(
            flat,
            documents: [("/", doc)],
            options: CSSOptimizationOptions(bundling: .sharedOnly, compactClasses: false)
        )
        let css = opt.sharedCSS ?? ""
        #expect(css.contains("--kf-only"))
        #expect(css.contains("--inline-only"))
        #expect(!css.contains("--truly-dead"))
        // Tokenized animation-name pruning keeps `fade-in` and drops `fade` (no substring collision!).
        #expect(css.contains("@keyframes fade-in"))
        #expect(!css.contains("@keyframes fade{"))
    }

    @Test("CSSColor colorMix & AemiCSSLinter APCA + alpha compositing work end to end")
    func colorMixAndAPCALinting() {
        let translucent = CSSColor.rgb(RGB(red: 0, green: 0, blue: 0), alpha: 0.25)
        let white = CSSColor.hex("#ffffff")
        // 25% black over white is light gray (~1.6:1), MUST warn on both WCAG and APCA!
        let diags = AemiCSSLinter.checkContrast(
            foreground: translucent,
            background: white,
            minimumRatio: 4.5,
            minimumAPCA: 60,
            label: "muted"
        )
        #expect(diags.contains { $0.ruleID == "css.lowContrast" })
        #expect(diags.contains { $0.ruleID == "css.lowAPCA" })
    }

    @Test("Differential Cascade Level 4 Fuzz Oracle: 120 random multi-page stylesheets preserve exact computed styles")
    func differentialCascadeFuzzOracle() throws {
        var rng = SeededRNG(seed: 0xA3E1_C550_2026)
        let classNames = ["alpha", "beta", "gamma", "delta", "eps", "zeta"]
        let layers: [CSSLayer?] = [.reset, .base, .components, .overrides, nil]
        let propPools: [(String, [String])] = [
            ("color", ["#111", "#222", "#333", "#444", "#555"]),
            ("background-color", ["#fff", "#eee", "#ddd"]),
            ("margin-top", ["4px", "8px", "12px"]),
            ("margin-right", ["4px", "8px"]),
            ("margin-bottom", ["4px", "8px", "12px"]),
            ("margin-left", ["4px", "8px"]),
            ("margin", ["4px", "8px 4px", "2px 4px 6px 8px"]),
            ("padding-block-start", ["4px", "8px"]),
            ("padding-block-end", ["4px", "8px"]),
            ("display", ["block", "flex", "grid"])
        ]

        let strategies: [MultiPageBundlingStrategy] = [
            .sharedOnly,
            .inlineOnly,
            .expectedVisits(2.2, inlineAllThreshold: 0)
        ]

        for trial in 0 ..< 120 {
            // Generate 3–4 pages with random element trees & class combinations.
            let pageCount = 3 + Int(rng.next() % 2)
            var rawPages: [(String, String)] = []
            for p in 0 ..< pageCount {
                var body = ""
                let elemCount = 4 + Int(rng.next() % 5)
                for _ in 0 ..< elemCount {
                    var chosen: [String] = []
                    for c in classNames where (rng.next() % 3) == 0 {
                        chosen.append(c)
                    }
                    let clsAttr = chosen.isEmpty ? "" : " class=\"\(chosen.joined(separator: " "))\""
                    let tag = (rng.next() % 2 == 0) ? "div" : "span"
                    if rng.next() % 2 == 0 {
                        body +=
                            "<section class=\"\(classNames[Int(rng.next() % UInt64(classNames.count))])\"><\(tag)\(clsAttr)>x</\(tag)></section>"
                    } else {
                        body += "<\(tag)\(clsAttr)>x</\(tag)>"
                    }
                }
                rawPages.append(("/p\(p)", "<!doctype html><html><body>\(body)</body></html>"))
            }

            // Generate 10–18 rules with mixed layers, !important, combinators, and shorthands.
            let ruleCount = 10 + Int(rng.next() % 9)
            var rules: [CSSFlatRule] = []
            for _ in 0 ..< ruleCount {
                let layer = layers[Int(rng.next() % UInt64(layers.count))]
                let c1 = CSSClass(classNames[Int(rng.next() % UInt64(classNames.count))])
                let c2 = CSSClass(classNames[Int(rng.next() % UInt64(classNames.count))])
                let selector: CSSSelector
                switch rng.next() % 4 {
                    case 0: selector = .class(c1)
                    case 1: selector = .compound([.class(c1), .class(c2)])
                    case 2: selector = .combined(.class(c1), .descendant, .class(c2))
                    default: selector = .element("div").appending(.class(c1))
                }
                let declCount = 1 + Int(rng.next() % 4)
                var decls: [CSSDeclaration] = []
                for _ in 0 ..< declCount {
                    let (prop, vals) = propPools[Int(rng.next() % UInt64(propPools.count))]
                    let val = vals[Int(rng.next() % UInt64(vals.count))]
                    let imp = (rng.next() % 5) == 0
                    decls.append(CSSDeclaration(property: prop, value: val, isImportant: imp))
                }
                rules.append(CSSFlatRule(layer: layer, selector: selector, declarations: decls))
            }

            let originalSheet = FlattenedStyleSheet(
                layerOrder: [.reset, .base, .components, .overrides],
                rules: rules
            )
            let docs = rawPages.map { ($0.0, HTMLParser.parse(Array($0.1.utf8))) }
            let strategy = strategies[trial % strategies.count]
            let compact = (trial % 2) == 0
            let opts = CSSOptimizationOptions(
                pruneUnusedRules: true,
                pruneUnusedVariables: true,
                factorDeclarations: true,
                factoringByteThreshold: 4,
                bundling: strategy,
                compactClasses: compact
            )

            let optimized = AemiCSSOptimizer.optimize(originalSheet, documents: docs, options: opts)
            let parsedShared = try optimized.sharedCSS.map { try CSSParser.parse($0) }

            for (idx, (route, rawHTML)) in rawPages.enumerated() {
                let before = Self.evaluateComputedStyles(sheets: [originalSheet], document: docs[idx].1)
                let rewrittenHTML = Self.rewriteHTMLClasses(rawHTML, classMap: optimized.classMap)
                let rewrittenDoc = HTMLParser.parse(Array(rewrittenHTML.utf8))
                var afterSheets: [FlattenedStyleSheet] = []
                if let parsedShared { afterSheets.append(parsedShared) }
                if let inlineCSS = optimized.perPageInlineCSS[route] {
                    afterSheets.append(try CSSParser.parse(inlineCSS))
                }
                let after = Self.evaluateComputedStyles(sheets: afterSheets, document: rewrittenDoc)
                #expect(
                    before == after,
                    "Cascade mismatch on trial \(trial) route \(route) (strategy=\(strategy), compact=\(compact))"
                )
            }
        }
    }
}
