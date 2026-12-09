internal import AemiCSS

/// Pass 1 helpers: dead custom-property reachability, unused `@keyframes`/`@font-face` pruning,
/// class/variable frequency mapping, and per-page selector incidence recomputation.
enum CSSPruner {
    static func pruneDeadVariables(_ flat: inout FlattenedStyleSheet, preserved: Set<String>) -> Int {
        var graph: [String: Set<String>] = [:]
        var roots: Set<String> = preserved
        for rule in flat.rules {
            for decl in rule.declarations {
                let refs = CSSVariableName.extractReferences(in: decl.value)
                if decl.property.hasPrefix("--") {
                    graph[decl.property, default: []].formUnion(refs)
                } else {
                    roots.formUnion(refs)
                }
            }
        }
        for page in flat.pageRules {
            for decl in page.declarations { roots.formUnion(CSSVariableName.extractReferences(in: decl.value)) }
        }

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

    static func pruneAtRules(_ flat: inout FlattenedStyleSheet) {
        var usedAnimValues: [String] = []
        var usedFontValues: [String] = []
        for rule in flat.rules {
            for decl in rule.declarations {
                if decl.property == "animation" || decl.property == "animation-name" {
                    usedAnimValues.append(decl.value)
                } else if decl.property == "font-family" || decl.property.hasPrefix("--font") {
                    usedFontValues.append(decl.value)
                }
            }
        }
        flat.keyframes = flat.keyframes.filter { kf in usedAnimValues.contains { $0.contains(kf.name) } }
        flat.fontFaces = flat.fontFaces.filter { face in usedFontValues.contains { $0.contains(face.family) } }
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
}
