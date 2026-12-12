internal import AemiCSS
internal import AemiKernel

extension DeclarationFactorer {
    struct CandidateBiclique {
        let ruleIndices: [Int]
        let declarations: [CSSDeclaration]
        let placementIndex: Int
        let byteGain: Int
    }

    static func findBestBiclique(
        in rules: [CSSFlatRule],
        csdg: CascadeDependencyGraph,
        classMap: [CSSClass: String],
        variableMap: [String: String],
        threshold: Int
    ) -> CandidateBiclique? {
        var declToID: [CSSDeclaration: Int] = [:]
        var idToDecl: [CSSDeclaration] = []
        var matrix: [[Int]] = []
        matrix.reserveCapacity(rules.count)

        for rule in rules {
            var row: [Int] = []
            row.reserveCapacity(rule.declarations.count)
            for decl in rule.declarations {
                let id: Int
                if let existing = declToID[decl] {
                    id = existing
                } else {
                    id = idToDecl.count
                    declToID[decl] = id
                    idToDecl.append(decl)
                }
                row.append(id)
            }
            matrix.append(row)
        }

        guard !idToDecl.isEmpty else { return nil }

        let selectorByteLengths = rules.map { $0.selector.render(classMap: classMap).utf8.count }
        let declByteLengths = idToDecl.map { serializedDeclBytes($0, variableMap: variableMap) }

        let concepts = FormalConceptLattice.enumerateConcepts(
            objectAttributes: matrix,
            attributeCount: idToDecl.count,
            minExtent: 2,
            minIntent: 1,
            maxConcepts: 512
        )

        var best: CandidateBiclique?
        var seenGroups: Set<[Int]> = []

        for concept in concepts where seenGroups.insert(concept.extent).inserted {
            evaluateConcept(
                extent: concept.extent,
                intentIDs: concept.intent,
                in: rules,
                idToDecl: idToDecl,
                selectorByteLengths: selectorByteLengths,
                declByteLengths: declByteLengths,
                csdg: csdg,
                threshold: threshold,
                best: &best
            )
        }

        var declToRules: [Int: [Int]] = [:]
        for (ruleIdx, row) in matrix.enumerated() {
            for attrID in Set(row) { declToRules[attrID, default: []].append(ruleIdx) }
        }
        for (_, group) in declToRules where group.count >= 2 && seenGroups.insert(group).inserted {
            let firstSet = Set(matrix[group[0]])
            let sharedIDs = firstSet.filter { attr in group.dropFirst().allSatisfy { matrix[$0].contains(attr) } }
            guard !sharedIDs.isEmpty else { continue }
            evaluateConcept(
                extent: group,
                intentIDs: sharedIDs.sorted(),
                in: rules,
                idToDecl: idToDecl,
                selectorByteLengths: selectorByteLengths,
                declByteLengths: declByteLengths,
                csdg: csdg,
                threshold: threshold,
                best: &best
            )
        }

        return best
    }

    // swiftlint:disable:next function_parameter_count
    private static func evaluateConcept(
        extent group: [Int],
        intentIDs: [Int],
        in rules: [CSSFlatRule],
        idToDecl: [CSSDeclaration],
        selectorByteLengths: [Int],
        declByteLengths: [Int],
        csdg: CascadeDependencyGraph,
        threshold: Int,
        best: inout CandidateBiclique?
    ) {
        let intentSet = Set(intentIDs.map { idToDecl[$0] })
        let shared = rules[group[0]].declarations.filter { intentSet.contains($0) }
        guard !shared.isEmpty else { return }

        let props = CascadeDependencyGraph.stratumProperties(of: shared)
        guard let placement = csdg.validPlacement(for: group, properties: props) else { return }
        guard isIntraRuleSafe(group: group, rules: rules, intentSet: intentSet, placement: placement) else { return }

        let sharedBytes =
            intentIDs.reduce(0) { $0 + declByteLengths[$1] } + max(0, intentIDs.count - 1)
        var selectorCostForPartial = 0
        var allPartial = true
        for idx in group {
            if rules[idx].declarations.count > shared.count {
                selectorCostForPartial += selectorByteLengths[idx] + 1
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

    private static func isIntraRuleSafe(
        group: [Int],
        rules: [CSSFlatRule],
        intentSet: Set<CSSDeclaration>,
        placement: Int
    ) -> Bool {
        for idx in group {
            let decls = rules[idx].declarations
            var extractedPositions: [Int] = []
            var remainingPositions: [Int] = []
            for (pos, d) in decls.enumerated() {
                if intentSet.contains(d) {
                    extractedPositions.append(pos)
                } else {
                    remainingPositions.append(pos)
                }
            }
            for ePos in extractedPositions {
                let eProps = CascadeDependencyGraph.stratumProperties(of: [decls[ePos]])
                for rPos in remainingPositions {
                    let rProps = CascadeDependencyGraph.stratumProperties(of: [decls[rPos]])
                    guard !eProps.isDisjoint(with: rProps) else { continue }
                    if placement <= idx && rPos < ePos { return false }
                    if placement > idx && rPos > ePos { return false }
                }
            }
        }
        return true
    }

    private static func serializedDeclBytes(_ decl: CSSDeclaration, variableMap: [String: String]) -> Int {
        let prop = variableMap[decl.property] ?? decl.property
        let val =
            variableMap.isEmpty
            ? decl.value
            : CSSVariableName.rewriteReferences(in: decl.value) { variableMap[$0] }
        let suffix = decl.isImportant ? 10 : 0
        return prop.utf8.count + 1 + val.utf8.count + suffix
    }
}
