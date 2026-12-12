# AemiCSS

Typed Swift 6.4 CSS DSL, CSS Syntax Level 3 parser, compile-time validation macros, linter, and DOM-aware cascade-safe optimizer & multi-page bundler.

## Modules

- **`AemiCSS`**: Leading-dot nested CSS DSL (`Hover`, `Focus`, `Active`, `Disabled`, `Media(.dark/.light/.reducedMotion)`), strongly typed values (`CSSLength`, `CSSColor`, `CSSVariable<V>` including `Int: CSSValue`, `CSSCalc`, `CSSSelector`, `appearance`, `aspectRatio`, `border(.none)`, unitless `lineHeight`, `cursor(.grab/.grabbing)`, `@layer`, `@media`, `@container`, `@supports`, `@font-face`, `@page`, `@keyframes`), `AemiColor` bridge, compile-time `#cssColor`/`#cssLength`/`#cssVar`/`@CSSTokens` (synthesizing `static let allTokens: [CSSClass]`) macros, and canonical serializer.
- **`AemiCSSParser`**: CSS Syntax Level 3 tokenizer and recursive-descent stylesheet/selector/value parser.
- **`AemiCSSLinter`**: Static & build-time validator with `#fileID`/`#line` diagnostics for string-expressible values, malformed colors/variables, and WCAG 2.1 / APCA contrast checks via `AemiColor`.
- **`AemiCSSOptimizer`**: Cascade-Safe Dependency Graph (CSDG), DOM-aware dead-rule/variable/at-rule pruning over `AemiHTML.HTMLDocument` (or raw HTML), `preservedClasses` retention across Pass 1/3/4 and `pruneUnusedRules: false` bypass in `.inlineOnly`, cascade-safe biclique declaration factoring, optimal multi-page shared-chunk vs critical-inline bundling, and frequency-ordered class compaction.
