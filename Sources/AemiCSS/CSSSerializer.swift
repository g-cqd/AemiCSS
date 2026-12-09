/// Serializes a `StyleSheet` or `FlattenedStyleSheet` into compact or formatted CSS text,
/// safely neutralizing HTML `</style` breakout sequences.
public enum CSSSerializer {
    public static func serialize(
        _ sheet: StyleSheet,
        classMap: [CSSClass: String] = [:],
        variableMap: [String: String] = [:],
        pretty: Bool = false
    ) -> String {
        serialize(sheet.flattened(), classMap: classMap, variableMap: variableMap, pretty: pretty)
    }

    public static func serialize(
        _ flat: FlattenedStyleSheet,
        classMap: [CSSClass: String] = [:],
        variableMap: [String: String] = [:],
        pretty: Bool = false
    ) -> String {
        var chunks: [String] = []
        let sep = pretty ? "\n" : ""

        if !flat.layerOrder.isEmpty {
            let names = flat.layerOrder.map(\.name).joined(separator: ",")
            chunks.append("@layer \(names);")
        }

        for face in flat.fontFaces {
            let body =
                "font-family:\"\(face.family)\";src:\(face.src);font-weight:\(face.weight.cssText);"
                + "font-style:\(face.style.cssText);font-display:\(face.display.cssText)"
            chunks.append("@font-face{\(body)}")
        }

        for page in flat.pageRules {
            let head = page.pseudo.map { "@page :\($0)" } ?? "@page"
            let body = serializeDeclarations(page.declarations, variableMap: variableMap)
            chunks.append("\(head){\(body)}")
        }

        for kf in flat.keyframes {
            let stops = kf.stops
                .map { "\($0.label){\(serializeDeclarations($0.declarations, variableMap: variableMap))}" }
                .joined()
            chunks.append("@keyframes \(kf.name){\(stops)}")
        }

        let groupedByLayer = groupRules(flat.rules)
        for group in groupedByLayer {
            let body = serializeConditionGroups(group.rules, classMap: classMap, variableMap: variableMap)
            guard !body.isEmpty else { continue }
            if let layer = group.layer {
                chunks.append("@layer \(layer.name){\(body)}")
            } else {
                chunks.append(body)
            }
        }

        return sanitizeForStyleTag(chunks.joined(separator: sep))
    }

    private struct LayerGroup {
        let layer: CSSLayer?
        var rules: [CSSFlatRule]
    }

    private static func groupRules(_ rules: [CSSFlatRule]) -> [LayerGroup] {
        var groups: [LayerGroup] = []
        for rule in rules where !rule.declarations.isEmpty {
            if let last = groups.indices.last, groups[last].layer == rule.layer {
                groups[last].rules.append(rule)
            } else {
                groups.append(LayerGroup(layer: rule.layer, rules: [rule]))
            }
        }
        return groups
    }

    private static func serializeConditionGroups(
        _ rules: [CSSFlatRule],
        classMap: [CSSClass: String],
        variableMap: [String: String]
    ) -> String {
        var output = ""
        var i = 0
        while i < rules.count {
            let conds = rules[i].conditions
            var j = i
            var inner = ""
            while j < rules.count, rules[j].conditions == conds {
                let sel = rules[j].selector.render(classMap: classMap)
                let body = serializeDeclarations(rules[j].declarations, variableMap: variableMap)
                if !sel.isEmpty, !body.isEmpty {
                    inner += "\(sel){\(body)}"
                }
                j += 1
            }
            if !inner.isEmpty {
                var wrapped = inner
                for cond in conds.reversed() {
                    wrapped = "\(cond.atRuleHeader){\(wrapped)}"
                }
                output += wrapped
            }
            i = j
        }
        return output
    }

    private static func serializeDeclarations(
        _ declarations: [CSSDeclaration],
        variableMap: [String: String]
    ) -> String {
        declarations.map { decl in
            let prop = variableMap[decl.property] ?? decl.property
            let val = rewriteVariables(in: decl.value, map: variableMap)
            return decl.isImportant ? "\(prop):\(val)!important" : "\(prop):\(val)"
        }
        .joined(separator: ";")
    }

    private static func rewriteVariables(in value: String, map: [String: String]) -> String {
        guard !map.isEmpty else { return value }
        return CSSVariableName.rewriteReferences(in: value) { map[$0] }
    }

    /// Escapes `</style` (case-insensitive) so serialized CSS can never close an inline `<style>` tag.
    private static func sanitizeForStyleTag(_ css: String) -> String {
        guard css.contains("</") else { return css }
        let bytes = Array(css.utf8)
        let needle: [UInt8] = Array("</style".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if i + needle.count <= bytes.count {
                var match = true
                for k in 0 ..< needle.count {
                    let b = bytes[i + k]
                    let lower = (b >= 65 && b <= 90) ? (b + 32) : b
                    if lower != needle[k] {
                        match = false
                        break
                    }
                }
                if match {
                    out.append(contentsOf: "<\\/style".utf8)
                    i += needle.count
                    continue
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }
}
