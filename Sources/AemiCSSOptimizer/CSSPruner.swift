internal import AemiCSS

/// Pass 1 helpers: dead custom-property reachability (including `@keyframes` and inline HTML `style="..."`
/// roots), tokenized `@keyframes`/`@font-face` pruning, class/variable frequency mapping, and per-page
/// selector incidence recomputation.
enum CSSPruner {
    static func pruneDeadVariables(
        _ flat: inout FlattenedStyleSheet,
        indices: [(route: String, dom: DOMIndex)],
        preserved: Set<String>
    ) -> Int {
        var graph: [String: Set<String>] = [:]
        var roots: Set<String> = preserved
        collectVariableRoots(from: flat, indices: indices, graph: &graph, roots: &roots)

        var reachable = roots
        var queue = Array(roots)
        var head = 0
        while head < queue.count {
            let current = queue[head]
            head += 1
            for next in graph[current] ?? [] where reachable.insert(next).inserted {
                queue.append(next)
            }
        }

        var pruned = 0
        var updatedRules: [CSSFlatRule] = []
        for rule in flat.rules {
            let kept = rule.declarations.filter { decl in
                guard decl.property.hasPrefix("--") else { return true }
                if reachable.contains(decl.property) { return true }
                pruned += 1
                return false
            }
            if !kept.isEmpty {
                updatedRules.append(
                    CSSFlatRule(
                        layer: rule.layer,
                        conditions: rule.conditions,
                        selector: rule.selector,
                        declarations: kept,
                        preserved: rule.preserved
                    )
                )
            }
        }
        flat.rules = updatedRules
        return pruned
    }

    private static func collectVariableRoots(
        from flat: FlattenedStyleSheet,
        indices: [(route: String, dom: DOMIndex)],
        graph: inout [String: Set<String>],
        roots: inout Set<String>
    ) {
        func record(_ decl: CSSDeclaration) {
            let refs = CSSVariableName.extractReferences(in: decl.value)
            if decl.property.hasPrefix("--") {
                graph[decl.property, default: []].formUnion(refs)
            } else {
                roots.formUnion(refs)
            }
        }
        for rule in flat.rules {
            for decl in rule.declarations { record(decl) }
        }
        for page in flat.pageRules {
            for decl in page.declarations {
                roots.formUnion(CSSVariableName.extractReferences(in: decl.value))
            }
        }
        for kf in flat.keyframes {
            for stop in kf.stops {
                for decl in stop.declarations { record(decl) }
            }
        }
        for entry in indices {
            for inlineStyle in entry.dom.inlineStyleValues {
                roots.formUnion(CSSVariableName.extractReferences(in: inlineStyle))
            }
        }
    }

    static func pruneAtRules(
        _ flat: inout FlattenedStyleSheet,
        indices: [(route: String, dom: DOMIndex)]
    ) {
        var usedAnimNames: Set<String> = []
        var usedFontFamilies: Set<String> = []

        func harvestDeclaration(property: String, value: String) {
            if property == "animation" || property == "animation-name" {
                for token in tokenizeAnimationNames(value) { usedAnimNames.insert(token) }
            } else if property == "font-family" || property == "font" || property.hasPrefix("--font") {
                for fam in tokenizeFontFamilies(value) { usedFontFamilies.insert(fam) }
            }
        }

        for rule in flat.rules {
            for decl in rule.declarations {
                harvestDeclaration(property: decl.property, value: decl.value)
            }
        }
        for entry in indices {
            for inlineStyle in entry.dom.inlineStyleValues {
                for part in inlineStyle.split(separator: ";") {
                    guard let colon = part.firstIndex(of: ":") else { continue }
                    let prop = trimWhitespace(part[..<colon]).lowercased()
                    let val = trimWhitespace(part[part.index(after: colon)...])
                    harvestDeclaration(property: prop, value: val)
                }
            }
        }

        flat.keyframes = flat.keyframes.filter { usedAnimNames.contains($0.name) }
        flat.fontFaces = flat.fontFaces.filter { usedFontFamilies.contains($0.family.lowercased()) }
    }

    static func buildClassMap(
        flat: FlattenedStyleSheet,
        indices: [(route: String, dom: DOMIndex)],
        options: CSSOptimizationOptions
    ) -> [CSSClass: String] {
        guard options.compactClasses else { return [:] }
        var tokens: Set<CSSClass> = []
        var cssFreq: [CSSClass: Int] = [:]
        for rule in flat.rules {
            var local: Set<CSSClass> = []
            rule.selector.referencedClasses(into: &local)
            for t in local {
                tokens.insert(t)
                cssFreq[t, default: 0] += 1
            }
        }
        var htmlFreq: [String: Int] = [:]
        for entry in indices {
            for (cls, count) in entry.dom.classFrequencies { htmlFreq[cls, default: 0] += count }
        }
        return ClassCompactor.buildClassMap(
            tokens: tokens,
            htmlFrequencies: htmlFreq,
            cssFrequencies: cssFreq,
            reserved: options.preservedClasses
        )
    }

    static func buildVariableMap(flat: FlattenedStyleSheet, preserved: Set<String>) -> [String: String] {
        var counts: [String: Int] = [:]
        for rule in flat.rules {
            for decl in rule.declarations {
                if decl.property.hasPrefix("--") { counts[decl.property, default: 0] += 1 }
                for ref in CSSVariableName.extractReferences(in: decl.value) { counts[ref, default: 0] += 1 }
            }
        }
        for kf in flat.keyframes {
            for stop in kf.stops {
                for decl in stop.declarations {
                    if decl.property.hasPrefix("--") { counts[decl.property, default: 0] += 1 }
                    for ref in CSSVariableName.extractReferences(in: decl.value) { counts[ref, default: 0] += 1 }
                }
            }
        }
        return ClassCompactor.buildVariableMap(variables: counts, preserved: preserved)
    }

    static func recomputeIncidence(
        rules: [CSSFlatRule],
        indices: [(route: String, dom: DOMIndex)],
        isAlwaysLive: (CSSSelector) -> Bool
    ) -> [[Bool]] {
        guard !indices.isEmpty else { return [] }
        return rules.map { rule in
            if rule.preserved || rule.selector.flattenedList.contains(where: isAlwaysLive) {
                return Array(repeating: true, count: indices.count)
            }
            return indices.map { $0.dom.matchesAny(rule.selector) }
        }
    }

    /// Tokenizes CSS `animation` / `animation-name` shorthand values into identifier tokens
    /// (avoiding substring false positives like `"fade"` matching `"fade-in"`).
    private static func tokenizeAnimationNames(_ value: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var parenDepth = 0
        for ch in value {
            if ch == "(" {
                parenDepth += 1
                if !current.isEmpty {
                    tokens.append(current)
                    current.removeAll(keepingCapacity: true)
                }
                continue
            }
            if ch == ")" {
                parenDepth = max(0, parenDepth - 1)
                continue
            }
            guard parenDepth == 0 else { continue }
            if ch == "," || ch.isWhitespace || ch == "\"" || ch == "'" {
                if !current.isEmpty {
                    tokens.append(current)
                    current.removeAll(keepingCapacity: true)
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// Tokenizes a CSS `font-family` comma-separated list, unquoting string family names.
    private static func tokenizeFontFamilies(_ value: String) -> [String] {
        var out: [String] = []
        for segment in value.split(separator: ",") {
            var trimmed = trimWhitespace(segment)
            if (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\""))
                || (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")),
                trimmed.count >= 2
            {
                trimmed = String(trimmed.dropFirst().dropLast())
            }
            if !trimmed.isEmpty {
                out.append(trimmed.lowercased())
            }
        }
        return out
    }

    private static func trimWhitespace(_ slice: Substring) -> String {
        var s = slice
        while let first = s.first, first.isWhitespace || first.isNewline { s = s.dropFirst() }
        while let last = s.last, last.isWhitespace || last.isNewline { s = s.dropLast() }
        return String(s)
    }
}
