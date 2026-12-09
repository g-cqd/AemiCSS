# Threat Model — AemiCSS

## Inputs

| Input | Trust | Limit | Tests |
|---|---|---|---|
| Author Swift CSS DSL (`StyleSheet`) | Trusted / semi-trusted repo code | Typed values + compile-time macros (`#cssColor`, `#cssLength`, `#cssVar`, `@CSSTokens`) + `AemiCSSLinter` diagnostics | `AemiCSSDSLTests`, `AemiCSSLinterTests` |
| Raw CSS source text (`CSSParser.parse`) | Untrusted stylesheet bytes | Bounded recursion depth (`maxDepth = 32`), finite UTF-8 byte scanner, no C `strtod`, strict Swift 6 memory safety | `AemiCSSParserTests` |
| Static HTML bytes / `HTMLDocument` (`AemiCSSOptimizer.optimize`) | Static build artifacts or untrusted HTML | Parsed exclusively via `AemiHTML.HTMLParser` (arena-backed, non-recursive); CSDG preserves cascade soundness | `AemiCSSOptimizerTests` |

## Trust boundaries

- **Untrusted CSS text → AST (`AemiCSSParser`):** All block and selector nesting is depth-capped (`maxDepth = 32` / `16`) so malicious deeply nested inputs cannot overflow the call stack.
- **Stylesheet → inline `<style>` tag (`CSSSerializer`):** Case-insensitive `</style` sequences are neutralized (`<\/style`) before emission so serialized CSS can never break out of an HTML `<style>` element.
- **HTML DOM → optimizer (`AemiCSSOptimizer`):** Selector matching operates strictly over the flat `DOMIndex` element array with bounded parent/sibling walks and zero recursive DOM traversal.
