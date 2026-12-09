internal import AemiCSS
internal import AemiCSSParser
internal import Testing

@Suite("AemiCSSParser · CSS Syntax Level 3 & Selectors")
struct AemiCSSParserTests {
    @Test("Parses layers, media queries, supports, selectors, comments, and !important")
    func parseFullStylesheet() throws {
        let raw = """
            /* leading comment */
            @layer reset, base, components;
            @font-face {
              font-family: "SF Pro Web";
              src: url("/assets/fonts/SFPro.woff2") format("woff2");
              font-weight: 1 1000;
              font-style: normal;
              font-display: swap;
            }
            @layer components {
              .card > h2, .row + .row[data-state="open"]:not(.hidden)::after {
                display: flex;
                color: var(--fg) !important;
              }
              @media (max-width: 40rem) {
                .card { padding: 0.5rem; }
              }
            }
            @page { size: A4; margin: 13mm; }
            @keyframes fade { from { opacity: 0; } to { opacity: 1; } }
            """
        let flat = try CSSParser.parse(raw)
        #expect(flat.layerOrder == [.reset, .base, .components])
        #expect(flat.fontFaces.count == 1)
        #expect(flat.fontFaces[0].family == "SF Pro Web")
        #expect(flat.pageRules.count == 1)
        #expect(flat.keyframes.count == 1)
        #expect(flat.rules.count == 2)
        #expect(flat.rules[0].declarations[1].isImportant)
        #expect(flat.rules[1].conditions.count == 1)
    }

    @Test("Computes accurate W3C selector specificity")
    func selectorSpecificity() throws {
        let a = try CSSSelectorParser.parse("#main .card > a:hover::after")
        #expect(a.specificity == CSSSpecificity(ids: 1, classes: 2, elements: 2))

        let b = try CSSSelectorParser.parse(":where(#main .card) p")
        #expect(b.specificity == CSSSpecificity(ids: 0, classes: 0, elements: 1))
    }

    @Test("Rejects excessive nesting depth safely")
    func depthLimit() {
        var nested = ".a { color: red; }"
        for _ in 0 ..< 40 {
            nested = "@media screen { \(nested) }"
        }
        #expect(throws: CSSParseError.nestingDepthExceeded(maxDepth: 32)) {
            _ = try CSSParser.parse(nested)
        }
    }
}
