internal import AemiCSS

/// Implements Pass 2 of RFC-001: cascade-safe exact rule merging and greedy weighted biclique
/// declaration factoring within each `(layer, conditions)` equivalence class.
enum DeclarationFactorer {
    struct Result: Sendable {
        let rules: [CSSFlatRule]
        let factoredGroups: Int
    }

    static func factor(
        rules: [CSSFlatRule],
        matchWitnesses: [Set<UInt64>]?,
        byteThreshold: Int,
        enablePartialFactoring: Bool
    ) -> Result {
        guard rules.count >= 2 else { return Result(rules: rules, factoredGroups: 0) }
        var totalFactored = 0
        var output: [CSSFlatRule] = []
        var cursor = 0

        while cursor < rules.count {
            let layer = rules[cursor].layer
            let conds = rules[cursor].conditions
            var end = cursor + 1
            while end < rules.count, rules[end].layer == layer, rules[end].conditions == conds {
                end += 1
            }
            let slice = Array(rules[cursor ..< end])
            let witnessSlice = matchWitnesses.map { Array($0[cursor ..< end]) }
            let ctxResult = factorContext(
                rules: slice,
                witnesses: witnessSlice,
                byteThreshold: byteThreshold,
                enablePartialFactoring: enablePartialFactoring
            )
            output.append(contentsOf: ctxResult.rules)
            totalFactored += ctxResult.factoredGroups
            cursor = end
        }
        return Result(rules: output, factoredGroups: totalFactored)
    }

    private static func factorContext(
        rules: [CSSFlatRule],
        witnesses: [Set<UInt64>]?,
        byteThreshold: Int,
        enablePartialFactoring: Bool
    ) -> Result {
        var current = rules
        var currentWitnesses = witnesses
        var factoredCount = 0

        // Pass 2.1: Exact identical-declaration rule merge (strictly profitable, CSDG-checked).
        let merged = mergeIdenticalRules(current, witnesses: currentWitnesses)
        current = merged.rules
        currentWitnesses = merged.witnesses
        factoredCount += merged.mergeCount

        guard enablePartialFactoring, current.count >= 2 else {
            return Result(rules: current, factoredGroups: factoredCount)
        }

        // Pass 2.2: Iterative greedy maximum byte-gain biclique peeling.
        let maxIterations = 32
        for _ in 0 ..< maxIterations {
            let csdg = CascadeDependencyGraph(rules: current, matchWitnesses: currentWitnesses)
            guard let best = findBestBiclique(in: current, csdg: csdg, threshold: byteThreshold) else {
                break
            }

            let extractedSet = Set(best.declarations)
            let groupedSelectors = best.ruleIndices.flatMap { current[$0].selector.flattenedList }
            let mergedSelector: CSSSelector =
                groupedSelectors.count == 1 ? groupedSelectors[0] : .list(groupedSelectors)
            let newRule = CSSFlatRule(
                layer: current[best.ruleIndices[0]].layer,
                conditions: current[best.ruleIndices[0]].conditions,
                selector: mergedSelector,
                declarations: best.declarations,
                preserved: best.ruleIndices.contains { current[$0].preserved }
            )

            var nextRules: [CSSFlatRule] = []
            var nextWitnesses: [Set<UInt64>]? = currentWitnesses == nil ? nil : []
            var unionWitness: Set<UInt64> = []
            if let w = currentWitnesses {
                for idx in best.ruleIndices { unionWitness.formUnion(w[idx]) }
            }

            var inserted = false
            for (idx, rule) in current.enumerated() {
                if !inserted, idx == best.placementIndex {
                    nextRules.append(newRule)
                    nextWitnesses?.append(unionWitness)
                    inserted = true
                }
                if best.ruleIndices.contains(idx) {
                    let remaining = rule.declarations.filter { !extractedSet.contains($0) }
                    if !remaining.isEmpty {
                        nextRules.append(
                            CSSFlatRule(
                                layer: rule.layer,
                                conditions: rule.conditions,
                                selector: rule.selector,
                                declarations: remaining,
                                preserved: rule.preserved
                            )
                        )
                        if let w = currentWitnesses { nextWitnesses?.append(w[idx]) }
                    }
                } else {
                    nextRules.append(rule)
                    if let w = currentWitnesses { nextWitnesses?.append(w[idx]) }
                }
            }
            if !inserted {
                nextRules.append(newRule)
                nextWitnesses?.append(unionWitness)
            }

            current = nextRules
            currentWitnesses = nextWitnesses
            factoredCount += 1
        }

        return Result(rules: current, factoredGroups: factoredCount)
    }

    private static func mergeIdenticalRules(
        _ rules: [CSSFlatRule],
        witnesses: [Set<UInt64>]?
    ) -> (rules: [CSSFlatRule], witnesses: [Set<UInt64>]?, mergeCount: Int) {
        let csdg = CascadeDependencyGraph(rules: rules, matchWitnesses: witnesses)
        var declKeyToIndices: [[CSSDeclaration]: [Int]] = [:]
        var keyOrder: [[CSSDeclaration]] = []

        for (idx, rule) in rules.enumerated() {
            if declKeyToIndices[rule.declarations] == nil {
                keyOrder.append(rule.declarations)
            }
            declKeyToIndices[rule.declarations, default: []].append(idx)
        }

        var absorbed: Set<Int> = []
        var replacementAt: [Int: (CSSFlatRule, Set<UInt64>)] = [:]
        var merges = 0

        for key in keyOrder {
            guard let group = declKeyToIndices[key], group.count >= 2 else { continue }
            let props = Set(key.flatMap(\.affectedLonghands))
            guard let placement = csdg.validPlacement(for: group, properties: props) else { continue }

            let targetSlot = group.first { $0 >= placement } ?? group[0]
            let selectors = group.flatMap { rules[$0].selector.flattenedList }
            let combined: CSSSelector = selectors.count == 1 ? selectors[0] : .list(selectors)
            let mergedRule = CSSFlatRule(
                layer: rules[targetSlot].layer,
                conditions: rules[targetSlot].conditions,
                selector: combined,
                declarations: key,
                preserved: group.contains { rules[$0].preserved }
            )
            var unionW: Set<UInt64> = []
            if let witnesses {
                for idx in group { unionW.formUnion(witnesses[idx]) }
            }
            for idx in group where idx != targetSlot { absorbed.insert(idx) }
            replacementAt[targetSlot] = (mergedRule, unionW)
            merges += 1
        }

        var outRules: [CSSFlatRule] = []
        var outW: [Set<UInt64>]? = witnesses == nil ? nil : []
        for idx in rules.indices where !absorbed.contains(idx) {
            if let rep = replacementAt[idx] {
                outRules.append(rep.0)
                outW?.append(rep.1)
            } else {
                outRules.append(rules[idx])
                if let witnesses { outW?.append(witnesses[idx]) }
            }
        }
        return (outRules, outW, merges)
    }

    private struct CandidateBiclique {
        let ruleIndices: [Int]
        let declarations: [CSSDeclaration]
        let placementIndex: Int
        let byteGain: Int
    }

    private static func findBestBiclique(
        in rules: [CSSFlatRule],
        csdg: CascadeDependencyGraph,
        threshold: Int
    ) -> CandidateBiclique? {
        var declToRules: [CSSDeclaration: [Int]] = [:]
        for (idx, rule) in rules.enumerated() {
            for decl in rule.declarations {
                declToRules[decl, default: []].append(idx)
            }
        }

        var seenGroups: Set<[Int]> = []
        var best: CandidateBiclique?

        for (_, group) in declToRules where group.count >= 2 {
            let sortedGroup = group.sorted()
            guard seenGroups.insert(sortedGroup).inserted else { continue }
            evaluateGroup(sortedGroup, in: rules, csdg: csdg, threshold: threshold, best: &best)
        }
        return best
    }

    private static func evaluateGroup(
        _ group: [Int],
        in rules: [CSSFlatRule],
        csdg: CascadeDependencyGraph,
        threshold: Int,
        best: inout CandidateBiclique?
    ) {
        // Compute maximal shared declaration closure B(A) preserving declaration order of the first rule.
        let firstDecls = rules[group[0]].declarations
        var shared: [CSSDeclaration] = []
        for decl in firstDecls where group.dropFirst().allSatisfy({ rules[$0].declarations.contains(decl) }) {
            shared.append(decl)
        }
        guard !shared.isEmpty else { return }

        let props = Set(shared.flatMap(\.affectedLonghands))
        guard let placement = csdg.validPlacement(for: group, properties: props) else { return }

        let sharedBytes = shared.map(\.cssText).joined(separator: ";").utf8.count
        var selectorCostForPartial = 0
        var allPartial = true
        for idx in group {
            if rules[idx].declarations.count > shared.count {
                selectorCostForPartial += rules[idx].selector.render().utf8.count + 1
            } else {
                allPartial = false
            }
        }
        let commaOverhead = group.count - 1
        let braceOverhead = allPartial ? 2 : 0
        let gain = (group.count - 1) * sharedBytes - selectorCostForPartial - commaOverhead - braceOverhead

        guard gain >= threshold else { return }
        if best == nil || gain > (best?.byteGain ?? Int.min) {
            best = CandidateBiclique(
                ruleIndices: group,
                declarations: shared,
                placementIndex: placement,
                byteGain: gain
            )
        }
    }
}
