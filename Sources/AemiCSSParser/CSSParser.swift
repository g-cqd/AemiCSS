public import AemiCSS

/// Recursive-descent CSS Syntax Level 3 stylesheet parser producing a ``FlattenedStyleSheet``.
public enum CSSParser {
    private static let maxDepth = 32

    public static func parse(_ source: String) throws(CSSParseError) -> FlattenedStyleSheet {
        var reader = CSSByteReader(bytes: Array(source.utf8))
        var sheet = FlattenedStyleSheet()
        try parseBlock(&reader, layer: nil, conditions: [], depth: 0, into: &sheet)
        return sheet
    }

    private static func parseBlock(
        _ r: inout CSSByteReader,
        layer: CSSLayer?,
        conditions: [CSSCondition],
        depth: Int,
        into sheet: inout FlattenedStyleSheet
    ) throws(CSSParseError) {
        guard depth <= maxDepth else { throw .nestingDepthExceeded(maxDepth: maxDepth) }
        while !r.isAtEnd {
            r.skipSpaceAndComments()
            guard let b = r.peek else { break }
            if b == 125 {
                r.index += 1
                return
            }
            if b == 64 {
                try parseAtRule(&r, layer: layer, conditions: conditions, depth: depth, into: &sheet)
            } else {
                let (selRaw, term) = r.readUntil(stopBytes: [123, 125, 59])
                if term == 125 { return }
                guard term == 123 else { continue }
                let decls = parseDeclarationList(&r)
                guard !selRaw.isEmpty, !decls.isEmpty else { continue }
                let selector = (try? CSSSelectorParser.parse(selRaw)) ?? .raw(selRaw)
                sheet.rules.append(
                    CSSFlatRule(layer: layer, conditions: conditions, selector: selector, declarations: decls)
                )
            }
        }
    }

    private static func parseAtRule(
        _ r: inout CSSByteReader,
        layer: CSSLayer?,
        conditions: [CSSCondition],
        depth: Int,
        into sheet: inout FlattenedStyleSheet
    ) throws(CSSParseError) {
        let (prelude, term) = r.readUntil(stopBytes: [123, 59, 125])
        let parts = prelude.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        let keyword = parts.first.map { $0.lowercased() } ?? ""
        let rest = parts.count > 1 ? CSSByteReader.trimBytes(Array(parts[1].utf8)) : ""

        if term == 59 {
            if keyword == "@layer" {
                for name in rest.split(separator: ",").map({ CSSByteReader.trimBytes(Array($0.utf8)) })
                where !name.isEmpty {
                    let parsed = parseLayerName(name)
                    if !sheet.layerOrder.contains(parsed) { sheet.layerOrder.append(parsed) }
                }
            }
            return
        }
        guard term == 123 else { return }

        switch keyword {
            case "@layer":
                let targetLayer = parseLayerName(rest)
                if !sheet.layerOrder.contains(targetLayer) { sheet.layerOrder.append(targetLayer) }
                try parseBlock(&r, layer: targetLayer, conditions: conditions, depth: depth + 1, into: &sheet)
            case "@media":
                try parseBlock(
                    &r,
                    layer: layer,
                    conditions: conditions + [.media(.raw(rest))],
                    depth: depth + 1,
                    into: &sheet
                )
            case "@supports":
                try parseBlock(
                    &r,
                    layer: layer,
                    conditions: conditions + [.rawSupports(rest)],
                    depth: depth + 1,
                    into: &sheet
                )
            case "@container":
                let q = rest.hasPrefix("(") && rest.hasSuffix(")") ? String(rest.dropFirst().dropLast()) : rest
                try parseBlock(
                    &r,
                    layer: layer,
                    conditions: conditions + [.container(name: nil, query: q)],
                    depth: depth + 1,
                    into: &sheet
                )
            case "@font-face":
                if let face = buildFontFace(from: parseDeclarationList(&r)) { sheet.fontFaces.append(face) }
            case "@page":
                let decls = parseDeclarationList(&r)
                let pseudo = rest.hasPrefix(":") ? String(rest.dropFirst()) : nil
                if !decls.isEmpty { sheet.pageRules.append(CSSPageRule(pseudo: pseudo, declarations: decls)) }
            case "@keyframes":
                let stops = parseKeyframesBody(&r)
                if !rest.isEmpty, !stops.isEmpty { sheet.keyframes.append(CSSKeyframes(name: rest, stops: stops)) }
            default:
                skipBalancedBlock(&r)
        }
    }

    private static func parseDeclarationList(_ r: inout CSSByteReader) -> [CSSDeclaration] {
        var decls: [CSSDeclaration] = []
        while !r.isAtEnd {
            r.skipSpaceAndComments()
            if r.peek == 125 {
                r.index += 1
                break
            }
            let (entry, term) = r.readUntil(stopBytes: [59, 125])
            if let colon = entry.firstIndex(of: ":") {
                let prop = CSSByteReader.trimBytes(Array(entry[..<colon].utf8))
                var val = CSSByteReader.trimBytes(Array(entry[entry.index(after: colon)...].utf8))
                var important = false
                if val.lowercased().hasSuffix("!important") {
                    important = true
                    val = CSSByteReader.trimBytes(Array(val.dropLast(10).utf8))
                }
                if !prop.isEmpty, !val.isEmpty {
                    let canonicalProp = prop.hasPrefix("--") ? prop : prop.lowercased()
                    decls.append(CSSDeclaration(property: canonicalProp, value: val, isImportant: important))
                }
            }
            if term == 125 { break }
        }
        return decls
    }

    private static func parseKeyframesBody(_ r: inout CSSByteReader) -> [CSSKeyframes.Stop] {
        var stops: [CSSKeyframes.Stop] = []
        while !r.isAtEnd {
            r.skipSpaceAndComments()
            if r.peek == 125 {
                r.index += 1
                break
            }
            let (label, term) = r.readUntil(stopBytes: [123, 125])
            guard term == 123 else { break }
            let decls = parseDeclarationList(&r)
            if !label.isEmpty, !decls.isEmpty {
                stops.append(CSSKeyframes.Stop(label, declarations: decls))
            }
        }
        return stops
    }

    private static func skipBalancedBlock(_ r: inout CSSByteReader) {
        var depth = 1
        while !r.isAtEnd, depth > 0 {
            let (_, term) = r.readUntil(stopBytes: [123, 125])
            if term == 123 { depth += 1 } else if term == 125 { depth -= 1 } else { break }
        }
    }

    private static func parseLayerName(_ name: String) -> CSSLayer {
        switch name.lowercased() {
            case "reset": .reset
            case "tokens": .tokens
            case "base": .base
            case "layout": .layout
            case "components": .components
            case "overrides": .overrides
            case "touch": .touch
            case "print": .print
            default: .custom(name)
        }
    }

    private static func buildFontFace(from decls: [CSSDeclaration]) -> CSSFontFace? {
        var family: String?
        var src: String?
        var weight = CSSTypographyValue.FontWeight.regular
        var style = CSSTypographyValue.FontStyle.normal
        var display = CSSTypographyValue.FontDisplay.swap
        for d in decls {
            switch d.property {
                case "font-family":
                    family =
                        d.value.hasPrefix("\"") && d.value.hasSuffix("\"")
                        ? String(d.value.dropFirst().dropLast()) : d.value
                case "src":
                    src = d.value
                case "font-weight":
                    let parts = d.value.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
                    if parts.count == 2 {
                        weight = .range(parts[0], parts[1])
                    } else if parts.count == 1 {
                        weight = .numeric(parts[0])
                    }
                case "font-style":
                    if let s = CSSTypographyValue.FontStyle(rawValue: d.value.lowercased()) { style = s }
                case "font-display":
                    if let fd = CSSTypographyValue.FontDisplay(rawValue: d.value.lowercased()) { display = fd }
                default:
                    break
            }
        }
        guard let family, let src else { return nil }
        return CSSFontFace(family: family, src: src, weight: weight, style: style, display: display)
    }
}
