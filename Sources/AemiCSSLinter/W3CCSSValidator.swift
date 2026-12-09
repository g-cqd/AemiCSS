internal import AemiCSS
internal import AemiCSSParser

/// W3C CSS Syntax Level 3 & CSS Values/Properties validator for raw serialized CSS strings.
/// Supports CSS Cascade Layers (`@layer`), CSS Containment Level 3 (`@container`, `container`,
/// `container-type`), CSS Borders Level 4 (`corner-shape`), CSS Color 4/5 (`light-dark()`,
/// `color-mix()`, `oklch()`, `oklab()`), and CSS Logical Properties.
public enum W3CCSSValidator {
    private static let knownAtRules: Set<String> = [
        "charset", "import", "namespace", "media", "supports", "document", "page",
        "font-face", "keyframes", "counter-style", "font-feature-values", "property",
        "layer", "container", "scope", "starting-style", "view-transition", "position-try"
    ]

    private static let colorProperties: Set<String> = [
        "color", "background-color", "border-color", "outline-color", "text-decoration-color",
        "fill", "stroke", "accent-color", "caret-color"
    ]

    /// Validates a serialized CSS stylesheet against W3C CSS Syntax Level 3 & property-value rules.
    public static func validate(_ css: String) -> [CSSDiagnostic] {
        var diagnostics: [CSSDiagnostic] = []
        checkLexicalBalance(css, into: &diagnostics)
        checkAtRules(css, into: &diagnostics)

        do {
            let flat = try CSSParser.parse(css)
            for rule in flat.rules { validateParsedRule(rule, into: &diagnostics) }
            for page in flat.pageRules {
                for decl in page.declarations { validateParsedDeclaration(decl, into: &diagnostics) }
            }
        } catch {
            diagnostics.append(
                CSSDiagnostic(severity: .error, ruleID: "w3c.css.syntax", message: "CSS syntax error: \(error)")
            )
        }
        return diagnostics
    }

    private struct BalanceState {
        var braces = 0
        var parens = 0
        var brackets = 0
        var inString: Character?
        var inComment = false
        var escaped = false
        var prev: Character = "\0"

        mutating func step(_ ch: Character) -> CSSDiagnostic? {
            if inComment {
                inComment = !(prev == "*" && ch == "/")
                prev = inComment ? ch : "\0"
                return nil
            }
            if let quote = inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == quote {
                    inString = nil
                }
                prev = ch
                return nil
            }
            if prev == "/", ch == "*" {
                inComment = true
                prev = "\0"
                return nil
            }
            prev = ch
            return updateDelimiters(ch)
        }

        private mutating func updateDelimiters(_ ch: Character) -> CSSDiagnostic? {
            switch ch {
                case "\"", "'": inString = ch
                case "{": braces += 1
                case "}":
                    braces -= 1
                    if braces < 0 {
                        return CSSDiagnostic(
                            severity: .error,
                            ruleID: "w3c.css.unbalancedBrace",
                            message: "Unexpected '}'"
                        )
                    }
                case "(": parens += 1
                case ")":
                    parens -= 1
                    if parens < 0 {
                        return CSSDiagnostic(
                            severity: .error,
                            ruleID: "w3c.css.unbalancedParen",
                            message: "Unexpected ')'"
                        )
                    }
                case "[": brackets += 1
                case "]":
                    brackets -= 1
                    if brackets < 0 {
                        return CSSDiagnostic(
                            severity: .error,
                            ruleID: "w3c.css.unbalancedBracket",
                            message: "Unexpected ']'"
                        )
                    }
                default: break
            }
            return nil
        }
    }

    private static func checkLexicalBalance(_ css: String, into out: inout [CSSDiagnostic]) {
        var state = BalanceState()
        for ch in css {
            if let diag = state.step(ch) {
                out.append(diag)
                return
            }
        }
        if state.inComment {
            out.append(
                CSSDiagnostic(severity: .error, ruleID: "w3c.css.unclosedComment", message: "Unclosed CSS comment '/*'")
            )
        }
        if state.inString != nil {
            out.append(
                CSSDiagnostic(
                    severity: .error,
                    ruleID: "w3c.css.unclosedString",
                    message: "Unclosed CSS string literal"
                )
            )
        }
        if state.braces != 0 {
            out.append(
                CSSDiagnostic(severity: .error, ruleID: "w3c.css.unbalancedBrace", message: "Unclosed '{' block")
            )
        }
        if state.parens != 0 {
            out.append(
                CSSDiagnostic(severity: .error, ruleID: "w3c.css.unbalancedParen", message: "Unclosed '(' group")
            )
        }
        if state.brackets != 0 {
            out.append(
                CSSDiagnostic(
                    severity: .error,
                    ruleID: "w3c.css.unbalancedBracket",
                    message: "Unclosed '[' attribute selector"
                )
            )
        }
    }

    private static func checkAtRules(_ css: String, into out: inout [CSSDiagnostic]) {
        let chars = Array(css)
        var i = 0
        var inQuote: Character?
        while i < chars.count {
            let ch = chars[i]
            if let q = inQuote {
                if ch == "\\" {
                    i += 2
                    continue
                }
                if ch == q { inQuote = nil }
                i += 1
                continue
            }
            if ch == "\"" || ch == "'" {
                inQuote = ch
                i += 1
                continue
            }
            if ch == "@" {
                let start = i + 1
                var end = start
                while end < chars.count, chars[end].isLetter || chars[end] == "-" { end += 1 }
                if end > start {
                    let name = String(chars[start ..< end]).lowercased()
                    if !name.hasPrefix("-webkit-") && !name.hasPrefix("-moz-") && !knownAtRules.contains(name) {
                        out.append(
                            CSSDiagnostic(
                                severity: .error,
                                ruleID: "w3c.css.unknownAtRule",
                                message: "Unknown CSS at-rule '@\(name)'"
                            )
                        )
                    }
                }
                i = end
                continue
            }
            i += 1
        }
    }

    private static func validateParsedRule(_ rule: CSSFlatRule, into out: inout [CSSDiagnostic]) {
        if case .raw(let text, let loc) = rule.selector {
            do {
                _ = try CSSSelectorParser.parse(text)
            } catch {
                out.append(
                    CSSDiagnostic(
                        severity: .error,
                        ruleID: "w3c.css.invalidSelector",
                        message: "Invalid selector '\(text)'",
                        location: loc
                    )
                )
            }
        }
        for decl in rule.declarations { validateParsedDeclaration(decl, into: &out) }
    }

    private static func trimWhitespace(_ s: String) -> String {
        let trimmedStart = s.drop(while: \.isWhitespace)
        return String(trimmedStart.reversed().drop(while: \.isWhitespace).reversed())
    }

    private static func validateParsedDeclaration(_ decl: CSSDeclaration, into out: inout [CSSDiagnostic]) {
        let prop = trimWhitespace(decl.property)
        let val = trimWhitespace(decl.value)
        if prop.isEmpty || val.isEmpty {
            out.append(
                CSSDiagnostic(
                    severity: .error,
                    ruleID: "w3c.css.emptyDeclaration",
                    message: "Empty CSS property or value in '\(prop): \(val)'",
                    location: decl.sourceLocation
                )
            )
            return
        }
        if prop.hasPrefix("--") {
            if !CSSVariableName(prop).isValid {
                out.append(
                    CSSDiagnostic(
                        severity: .error,
                        ruleID: "w3c.css.invalidCustomProperty",
                        message: "Invalid custom property name '\(prop)'",
                        location: decl.sourceLocation
                    )
                )
            }
            return
        }
        if !prop.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) {
            out.append(
                CSSDiagnostic(
                    severity: .error,
                    ruleID: "w3c.css.invalidPropertyName",
                    message: "Invalid CSS property identifier '\(prop)'",
                    location: decl.sourceLocation
                )
            )
            return
        }
        if colorProperties.contains(prop), !val.contains(" "), !AemiCSSLinter.isValidColorText(val) {
            out.append(
                CSSDiagnostic(
                    severity: .error,
                    ruleID: "w3c.css.invalidColor",
                    message: "Invalid CSS color value '\(val)' for '\(prop)'",
                    location: decl.sourceLocation
                )
            )
        }
    }
}
