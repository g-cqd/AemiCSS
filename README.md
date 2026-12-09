# AemiCSS

Typed Swift 6.4 CSS DSL, CSS Syntax Level 3 parser, compile-time validation macros, linter, and DOM-aware cascade-safe optimizer & multi-page bundler.

## Modules

- **`AemiCSS`**: Leading-dot nested CSS DSL, strongly typed values (`CSSLength`, `CSSColor`, `CSSVariable<V>`, `CSSCalc`, `CSSSelector`, `@layer`, `@media`, `@container`, `@supports`, `@font-face`, `@page`, `@keyframes`), `AemiColor` bridge, compile-time `#cssColor`/`#cssLength`/`#cssVar`/`@CSSTokens` macros, and canonical serializer.
- **`AemiCSSParser`**: CSS Syntax Level 3 tokenizer and recursive-descent stylesheet/selector/value parser.
- **`AemiCSSLinter`**: Static & build-time validator with `#fileID`/`#line` diagnostics for string-expressible values, malformed colors/variables, and WCAG 2.1 / APCA contrast checks via `AemiColor`.
- **`AemiCSSOptimizer`**: Cascade-Safe Dependency Graph (CSDG), DOM-aware dead-rule/variable/at-rule pruning over `AemiHTML.HTMLDocument` (or raw HTML), cascade-safe biclique declaration factoring, optimal multi-page shared-chunk vs critical-inline bundling, and frequency-ordered class compaction.
