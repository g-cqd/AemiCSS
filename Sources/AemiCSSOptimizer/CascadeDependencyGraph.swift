internal import AemiCSS
internal import AemiKernel

/// Cascade-Safe Dependency Graph (CSDG) respecting W3C CSS Cascade Level 4 semantics.
///
/// Key properties:
/// 1. **Stratum separation (`normal` vs `!important`):** Under CSS Cascade Level 4, normal and
///    `!important` declarations occupy disjoint priority strata (and `!important` reverses `@layer`
///    order). Within a layer, order sensitivity exists between two declarations on the same affected
///    longhand iff they share the same `isImportant` stratum, can match the same element (non-disjoint
///    witnesses or conservative unknown), and have equal selector specificity.
/// 2. **Cross-layer / bundling support:** When built over a whole flattened stylesheet (`sameLayerOnly: true`),
///    only rules in the same `@layer` (including both `nil` unlayered) can invert via document order,
///    producing the exact DAG required by Picard's (1976) `MinimumWeightClosure` in `MultiPageBundler`.
struct CascadeDependencyGraph: Sendable {
    /// Identifies an affected longhand property within a specific cascade stratum (`normal` or `!important`).
    struct StratumProperty: Hashable, Sendable {
        let longhand: String
        let isImportant: Bool
    }

    private let ruleCount: Int
    /// For each rule index `i`, maps `(longhand, isImportant)` -> sorted list of later conflicting rule indices `j > i`.
    private var forwardConflicts: [[StratumProperty: [Int]]]
    /// For each rule index `j`, maps `(longhand, isImportant)` -> sorted list of earlier conflicting rule indices `i < j`.
    private var backwardConflicts: [[StratumProperty: [Int]]]

    init(
        rules: [CSSFlatRule],
        matchWitnesses: [Set<UInt64>]?,
        sameLayerOnly: Bool = false
    ) {
        self.ruleCount = rules.count
        var fwd: [[StratumProperty: [Int]]] = Array(repeating: [:], count: rules.count)
        var bwd: [[StratumProperty: [Int]]] = Array(repeating: [:], count: rules.count)

        var propToRules: [StratumProperty: [Int]] = [:]
        for (idx, rule) in rules.enumerated() {
            var seenProps: Set<StratumProperty> = []
            for decl in rule.declarations {
                for lh in decl.affectedLonghands {
                    let key = StratumProperty(longhand: lh, isImportant: decl.isImportant)
                    if seenProps.insert(key).inserted {
                        propToRules[key, default: []].append(idx)
                    }
                }
            }
        }

        let specs = rules.map { $0.selector.flattenedList.map(\.specificity) }

        for (prop, indices) in propToRules where indices.count >= 2 {
            for aPos in 0 ..< indices.count {
                let i = indices[aPos]
                for bPos in (aPos + 1) ..< indices.count {
                    let j = indices[bPos]
                    if sameLayerOnly && rules[i].layer != rules[j].layer {
                        continue
                    }
                    if Self.mayConflict(i: i, j: j, specs: specs, witnesses: matchWitnesses) {
                        fwd[i][prop, default: []].append(j)
                        bwd[j][prop, default: []].append(i)
                    }
                }
            }
        }

        self.forwardConflicts = fwd
        self.backwardConflicts = bwd
    }

    /// Computes the set of `(longhand, isImportant)` stratum keys touched by `declarations`.
    static func stratumProperties(of declarations: [CSSDeclaration]) -> Set<StratumProperty> {
        var out: Set<StratumProperty> = []
        for decl in declarations {
            for lh in decl.affectedLonghands {
                out.insert(StratumProperty(longhand: lh, isImportant: decl.isImportant))
            }
        }
        return out
    }

    /// True iff moving declarations touching `properties` from rule `ruleIndex` to `targetIndex`
    /// violates zero cascade ordering dependencies.
    func canPlace(ruleIndex: Int, at targetIndex: Int, properties: Set<StratumProperty>) -> Bool {
        guard ruleIndex >= 0, ruleIndex < ruleCount else { return false }
        if targetIndex == ruleIndex { return true }
        if targetIndex > ruleIndex {
            let map = forwardConflicts[ruleIndex]
            for prop in properties {
                if let list = map[prop], list.contains(where: { $0 <= targetIndex }) {
                    return false
                }
            }
            return true
        }
        let map = backwardConflicts[ruleIndex]
        for prop in properties {
            if let list = map[prop], list.contains(where: { $0 >= targetIndex }) {
                return false
            }
        }
        return true
    }

    /// Finds a valid insertion position `k` in `first ... last` where every rule in `indices` can safely
    /// extract declarations touching `properties`, or `nil` if no single position is cascade-safe.
    func validPlacement(for indices: [Int], properties: Set<StratumProperty>) -> Int? {
        guard let first = indices.min(), let last = indices.max() else { return nil }
        for candidate in first ... last
        where indices.allSatisfy({ canPlace(ruleIndex: $0, at: candidate, properties: properties) }) {
            return candidate
        }
        return nil
    }

    /// Builds the reverse-conflict implication digraph for Picard's `MinimumWeightClosure`:
    /// whenever `i < j` conflict in document order (`i -> j` in CSDG), placing `j` in an earlier
    /// stylesheet (`shared`) REQUIRES `i` to also be placed in `shared` (`j -> i` implication edge),
    /// because leaving `i` in `<style>` after `<link>` would invert their cascade order.
    func sharedClosureDependencies() -> [[Int]] {
        var deps = [[Int]](repeating: [], count: ruleCount)
        for j in 0 ..< ruleCount {
            var preds: Set<Int> = []
            for list in backwardConflicts[j].values {
                for i in list { preds.insert(i) }
            }
            if !preds.isEmpty {
                deps[j] = preds.sorted()
            }
        }
        return deps
    }

    private static func mayConflict(
        i: Int,
        j: Int,
        specs: [[CSSSpecificity]],
        witnesses: [Set<UInt64>]?
    ) -> Bool {
        if let witnesses, !witnesses[i].isEmpty, !witnesses[j].isEmpty {
            if witnesses[i].isDisjoint(with: witnesses[j]) { return false }
        }
        for sa in specs[i] {
            for sb in specs[j] where sa == sb {
                return true
            }
        }
        return false
    }
}
