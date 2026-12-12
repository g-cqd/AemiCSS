public import AemiCSS
internal import AemiCSSParser
internal import AemiColor

/// Validates typed and string-expressible CSS stylesheets, emitting `#fileID`/`#line` diagnostics
/// for malformed colors, lengths, variables, selectors, and WCAG 2.1 contrast failures.
public enum AemiCSSLinter {
    private static let namedColors = Set(
        "transparent currentcolor inherit initial unset black white red green blue gray grey canvas canvastext"
            .split(separator: " ").map(String.init)
    )
    private static let lengthUnits = Set(
        "px rem em ch ex vw vh dvw dvh svw svh vi vb cqi cqb cqw cqh % mm cm pt fr"
            .split(separator: " ").map(String.init)
    )
    private static let lengthKeywords = Set(
        "0 auto none min-content max-content fit-content inherit initial"
            .split(separator: " ").map(String.init)
    )
    private static let lengthProperties = Set(
        "width min-width max-width height min-height max-height min-block-size min-inline-size font-size border-radius letter-spacing row-gap column-gap gap outline-offset inset inset-inline inset-inline-start inset-inline-end inset-block-start inset-block-end margin-block-start margin-block-end margin-inline-start margin-inline-end padding-block-start padding-block-end padding-inline-start padding-inline-end"
            .split(separator: " ").map(String.init)
    )

    /// Runs all static lint checks over a `StyleSheet`.
    public static func lint(_ sheet: StyleSheet) -> [CSSDiagnostic] {
        lint(sheet.flattened())
    }

    /// Runs all static lint checks over a `FlattenedStyleSheet`.
    public static func lint(_ flat: FlattenedStyleSheet) -> [CSSDiagnostic] {
        var diagnostics: [CSSDiagnostic] = []
        var declaredVars: Set<String> = []
        var colorVars: [String: CSSColor] = [:]

        for rule in flat.rules {
            validateSelector(rule.selector, into: &diagnostics)
            for decl in rule.declarations {
                if decl.property.hasPrefix("--") {
                    declaredVars.insert(decl.property)
                    if let c = decl.colorValue { colorVars[decl.property] = c }
                    if !CSSVariableName(decl.property).isValid {
                        emit(
                            .error,
                            "css.invalidVarName",
                            "Custom property '\(decl.property)' is not a valid CSS --ident",
                            decl.sourceLocation,
                            into: &diagnostics
                        )
                    }
                }
                validateDeclaration(decl, into: &diagnostics)
            }
        }

        for rule in flat.rules {
            for decl in rule.declarations {
                for ref in CSSVariableName.extractReferences(in: decl.value) where !declaredVars.contains(ref) {
                    emit(
                        .warning,
                        "css.undefinedVar",
                        "Custom property '\(ref)' referenced in '\(decl.property)' is never declared",
                        decl.sourceLocation,
                        into: &diagnostics
                    )
                }
            }
        }

        checkTokenContrast(colorVars: colorVars, into: &diagnostics)
        return diagnostics
    }

    /// Checks WCAG 2.1 contrast ratio (and optional APCA `Lc` perceptual lightness contrast) between
    /// a foreground and background `CSSColor` in both light and dark schemes, compositing translucent
    /// foreground layers over the background via `AemiColor.Layer`.
    public static func checkContrast(
        foreground: CSSColor,
        background: CSSColor,
        minimumRatio: Double = 4.5,
        minimumAPCA: Double? = nil,
        label: String,
        location: CSSSourceLocation? = nil
    ) -> [CSSDiagnostic] {
        var out: [CSSDiagnostic] = []
        for darkMode in [false, true] {
            guard
                let fgLayer = foreground.resolvedLayer(darkMode: darkMode),
                let bgLayer = background.resolvedLayer(darkMode: darkMode)
            else {
                continue
            }
            let bg = bgLayer.color
            let fg = fgLayer.opacity < 0.9999 ? fgLayer.over(bg) : fgLayer.color
            let scheme = darkMode ? "dark" : "light"

            var checks = [
                ContrastCheck(
                    ruleID: "css.lowContrast",
                    measured: Contrast.ratio(fg, bg),
                    floor: minimumRatio,
                    digits: 2,
                    labelText: "contrast ratio",
                    suffix: ":1"
                )
            ]
            if let minimumAPCA {
                checks.append(
                    ContrastCheck(
                        ruleID: "css.lowAPCA",
                        measured: abs(APCA.contrast(text: fg, background: bg)),
                        floor: minimumAPCA,
                        digits: 1,
                        labelText: "APCA |Lc|",
                        suffix: ""
                    )
                )
            }

            for check in checks where check.measured < check.floor {
                let formatted = CSSNumberFormat.format(check.measured, maxFractionDigits: check.digits)
                out.append(
                    CSSDiagnostic(
                        severity: .warning,
                        ruleID: check.ruleID,
                        message:
                            "\(label) (\(scheme) mode) \(check.labelText) \(formatted)\(check.suffix) is below \(check.floor)\(check.suffix)",
                        location: location
                    )
                )
            }
        }
        return out
    }

    private struct ContrastCheck {
        let ruleID: String
        let measured: Double
        let floor: Double
        let digits: Int
        let labelText: String
        let suffix: String
    }

    private static func validateSelector(_ selector: CSSSelector, into out: inout [CSSDiagnostic]) {
        switch selector {
            case .raw(let text, let loc):
                do {
                    _ = try CSSSelectorParser.parse(text)
                } catch {
                    out.append(
                        CSSDiagnostic(
                            severity: .error,
                            ruleID: "css.malformedSelector",
                            message: "Malformed raw selector '\(text)'",
                            location: loc
                        )
                    )
                }
            case .list(let items), .compound(let items), .is(let items), .where(let items):
                for item in items { validateSelector(item, into: &out) }
            case .combined(let a, _, let b):
                validateSelector(a, into: &out)
                validateSelector(b, into: &out)
            case .not(let inner):
                validateSelector(inner, into: &out)
            default:
                break
        }
    }

    private static func validateDeclaration(_ decl: CSSDeclaration, into out: inout [CSSDiagnostic]) {
        if let color = decl.colorValue {
            validateColor(color, property: decl.property, fallbackLoc: decl.sourceLocation, into: &out)
        } else if let raw = decl.unvalidatedLiteral, isLengthProperty(decl.property) {
            if !isValidLengthText(raw) {
                out.append(
                    CSSDiagnostic(
                        severity: .error,
                        ruleID: "css.invalidLength",
                        message: "Invalid CSS length literal '\(raw)' for '\(decl.property)'",
                        location: decl.sourceLocation
                    )
                )
            }
        }
    }

    private static func validateColor(
        _ color: CSSColor,
        property: String,
        fallbackLoc: CSSSourceLocation?,
        into out: inout [CSSDiagnostic]
    ) {
        switch color {
            case .raw(let text, let loc):
                if !isValidColorText(text) {
                    out.append(
                        CSSDiagnostic(
                            severity: .error,
                            ruleID: "css.invalidColor",
                            message: "Invalid CSS color literal '\(text)' for '\(property)'",
                            location: loc ?? fallbackLoc
                        )
                    )
                }
            case .hex(let raw):
                if !isValidHex(raw) {
                    out.append(
                        CSSDiagnostic(
                            severity: .error,
                            ruleID: "css.invalidColor",
                            message: "Invalid hex color '\(raw)' for '\(property)'",
                            location: fallbackLoc
                        )
                    )
                }
            case .lightDark(let a, let b):
                validateColor(a, property: property, fallbackLoc: fallbackLoc, into: &out)
                validateColor(b, property: property, fallbackLoc: fallbackLoc, into: &out)
            case .colorMix(_, let a, _, let b, _):
                validateColor(a, property: property, fallbackLoc: fallbackLoc, into: &out)
                validateColor(b, property: property, fallbackLoc: fallbackLoc, into: &out)
            default:
                break
        }
    }

    private static func checkTokenContrast(colorVars: [String: CSSColor], into out: inout [CSSDiagnostic]) {
        guard let bg = colorVars["--bg"] else { return }
        if let fg = colorVars["--fg"] {
            out.append(
                contentsOf: checkContrast(foreground: fg, background: bg, minimumRatio: 4.5, label: "--fg on --bg")
            )
        }
        if let muted = colorVars["--muted"] {
            out.append(
                contentsOf: checkContrast(
                    foreground: muted,
                    background: bg,
                    minimumRatio: 4.5,
                    label: "--muted on --bg"
                )
            )
        }
    }

    /// Validates a raw CSS color string (hex, named, `rgb()`, `oklch()`, `oklab()`, `hsl()`, `var()`, `light-dark()`, `color-mix()`).
    public static func isValidColorText(_ raw: String) -> Bool {
        let lower = raw.trimmingPrefix { $0.isWhitespace }.lowercased()
        guard !lower.isEmpty else { return false }
        if lower.hasPrefix("#") { return isValidHex(lower) }
        if namedColors.contains(lower) { return true }
        let funcs = [
            "rgb(", "rgba(", "hsl(", "hsla(", "oklch(", "oklab(", "lab(", "lch(", "var(", "light-dark(", "color-mix("
        ]
        return funcs.contains { lower.hasPrefix($0) } && lower.hasSuffix(")")
    }

    private static func isValidHex(_ raw: String) -> Bool {
        guard raw.hasPrefix("#") else { return false }
        let digits = raw.dropFirst()
        let okLen = digits.count == 3 || digits.count == 4 || digits.count == 6 || digits.count == 8
        return okLen && digits.allSatisfy(\.isHexDigit)
    }

    /// Validates a raw CSS length string (`0`, number + unit, math function, or `var()`).
    public static func isValidLengthText(_ raw: String) -> Bool {
        let lower = raw.trimmingPrefix { $0.isWhitespace }.lowercased()
        guard !lower.isEmpty else { return false }
        if lengthKeywords.contains(lower) { return true }
        if ["calc(", "min(", "max(", "clamp(", "var("].contains(where: { lower.hasPrefix($0) }), lower.hasSuffix(")") {
            return true
        }
        let split =
            lower.firstIndex { !($0.isASCII && ($0.isNumber || $0 == "." || $0 == "-" || $0 == "+")) } ?? lower.endIndex
        return Double(lower[..<split]) != nil && lengthUnits.contains(String(lower[split...]))
    }

    private static func isLengthProperty(_ prop: String) -> Bool {
        lengthProperties.contains(prop)
    }

    private static func emit(
        _ severity: CSSDiagnosticSeverity,
        _ ruleID: String,
        _ message: String,
        _ location: CSSSourceLocation?,
        into out: inout [CSSDiagnostic]
    ) {
        out.append(CSSDiagnostic(severity: severity, ruleID: ruleID, message: message, location: location))
    }
}
