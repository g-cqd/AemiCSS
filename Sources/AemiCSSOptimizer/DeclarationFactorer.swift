internal import AemiCSS
internal import AemiKernel

/// Implements Pass 2 of RFC-001: cascade-safe exact rule merging and Formal Concept Analysis
/// (Ganter's NextClosure via `AemiKernel.FormalConceptLattice`) weighted biclique declaration
/// factoring within each `(layer, conditions)` equivalence class.
///
/// Key formal guarantees:
/// 1. Exact identical-declaration merges insert at the exact CSDG-verified `placement` slot and
///    commit sequentially (updating the CSDG after each merge) so overlapping intervals can never
///    invert cascade order.
/// 2. Partial biclique cost modeling uses the already-computed compacted `classMap` and `variableMap`,
///    reflecting true emitted byte savings rather than uncompacted selector length.
enum DeclarationFactorer {
    struct Result: Sendable {
        let rules: [CSSFlatRule]
        let witnesses: [Set<UInt64>]?
        let factoredGroups: Int
    }

    static func factor(
        rules: [CSSFlatRule],
        matchWitnesses: [Set<UInt64>]?,
        classMap: [CSSClass: String] = [:],
        variableMap: [String: String] = [:],
        byteThreshold: Int,
        enablePartialFactoring: Bool
    ) -> Result {
        guard rules.count >= 2 else {
            return Result(rules: rules, witnesses: matchWitnesses, factoredGroups: 0)
        }
        var totalFactored = 0
        var output: [CSSFlatRule] = []
        var outWitnesses: [Set<UInt64>]? = matchWitnesses == nil ? nil : []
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
                classMap: classMap,
                variableMap: variableMap,
                byteThreshold: byteThreshold,
                enablePartialFactoring: enablePartialFactoring
            )
            output.append(contentsOf: ctxResult.rules)
            if let ctxW = ctxResult.witnesses {
                outWitnesses?.append(contentsOf: ctxW)
            }
            totalFactored += ctxResult.factoredGroups
            cursor = end
        }
        return Result(rules: output, witnesses: outWitnesses, factoredGroups: totalFactored)
    }

    // swiftlint:disable:next function_parameter_count
    private static func factorContext(
        rules: [CSSFlatRule],
        witnesses: [Set<UInt64>]?,
        classMap: [CSSClass: String],
        variableMap: [String: String],
        byteThreshold: Int,
        enablePartialFactoring: Bool
    ) -> Result {
        var current = rules
        var currentWitnesses = witnesses
        var factoredCount = 0

        // Pass 2.1: Sound exact identical-declaration rule merge (exact CSDG placement, non-interfering).
        let merged = mergeIdenticalRules(current, witnesses: currentWitnesses)
        current = merged.rules
        currentWitnesses = merged.witnesses
        factoredCount += merged.mergeCount

        guard enablePartialFactoring, current.count >= 2 else {
            return Result(rules: current, witnesses: currentWitnesses, factoredGroups: factoredCount)
        }

        // Pass 2.2: Iterative maximum compacted-byte-gain Formal Concept biclique peeling.
        let maxIterations = 64
        for _ in 0 ..< maxIterations {
            let csdg = CascadeDependencyGraph(rules: current, matchWitnesses: currentWitnesses)
            guard
                let best = findBestBiclique(
                    in: current,
                    csdg: csdg,
                    classMap: classMap,
                    variableMap: variableMap,
                    threshold: byteThreshold
                )
            else {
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

            let groupSet = Set(best.ruleIndices)
            var inserted = false
            for (idx, rule) in current.enumerated() {
                if !inserted, idx == best.placementIndex {
                    nextRules.append(newRule)
                    nextWitnesses?.append(unionWitness)
                    inserted = true
                }
                if groupSet.contains(idx) {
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

        return Result(rules: current, witnesses: currentWitnesses, factoredGroups: factoredCount)
    }

    /// Merges rules with identical declaration lists one group at a time, placing each merged rule
    /// at its exact CSDG-verified `placement` index and recomputing the CSDG so concurrent merges
    /// can never interfere on shared longhands.
    private static func mergeIdenticalRules(
        _ inputRules: [CSSFlatRule],
        witnesses inputWitnesses: [Set<UInt64>]?
    ) -> (rules: [CSSFlatRule], witnesses: [Set<UInt64>]?, mergeCount: Int) {
        var rules = inputRules
        var witnesses = inputWitnesses
        var merges = 0

        while true {
            var declKeyToIndices: [[CSSDeclaration]: [Int]] = [:]
            var keyOrder: [[CSSDeclaration]] = []
            for (idx, rule) in rules.enumerated() {
                if declKeyToIndices[rule.declarations] == nil {
                    keyOrder.append(rule.declarations)
                }
                declKeyToIndices[rule.declarations, default: []].append(idx)
            }

            let candidateKeys = keyOrder.filter { (declKeyToIndices[$0]?.count ?? 0) >= 2 }
            guard !candidateKeys.isEmpty else { break }

            let csdg = CascadeDependencyGraph(rules: rules, matchWitnesses: witnesses)
            var didMerge = false

            for key in candidateKeys {
                guard let group = declKeyToIndices[key], group.count >= 2 else { continue }
                let props = CascadeDependencyGraph.stratumProperties(of: key)
                guard let placement = csdg.validPlacement(for: group, properties: props) else { continue }

                let selectors = group.flatMap { rules[$0].selector.flattenedList }
                let combined: CSSSelector = selectors.count == 1 ? selectors[0] : .list(selectors)
                let mergedRule = CSSFlatRule(
                    layer: rules[group[0]].layer,
                    conditions: rules[group[0]].conditions,
                    selector: combined,
                    declarations: key,
                    preserved: group.contains { rules[$0].preserved }
                )
                var unionW: Set<UInt64> = []
                if let w = witnesses {
                    for idx in group { unionW.formUnion(w[idx]) }
                }

                let groupSet = Set(group)
                var nextRules: [CSSFlatRule] = []
                nextRules.reserveCapacity(rules.count - group.count + 1)
                var nextW: [Set<UInt64>]? = witnesses == nil ? nil : []
                var inserted = false

                for idx in rules.indices {
                    if !inserted, idx == placement {
                        nextRules.append(mergedRule)
                        nextW?.append(unionW)
                        inserted = true
                    }
                    if !groupSet.contains(idx) {
                        nextRules.append(rules[idx])
                        if let w = witnesses { nextW?.append(w[idx]) }
                    }
                }
                if !inserted {
                    nextRules.append(mergedRule)
                    nextW?.append(unionW)
                }

                rules = nextRules
                witnesses = nextW
                merges += 1
                didMerge = true
                break  // Recompute CSDG on updated indices to preserve strict transitivity.
            }

            if !didMerge { break }
        }

        return (rules, witnesses, merges)
    }
}
