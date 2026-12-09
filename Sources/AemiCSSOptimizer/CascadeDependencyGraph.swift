internal import AemiCSS

/// Cascade-Safe Dependency Graph (CSDG) within a single CSS context `(layer, conditions)`.
///
/// An edge `i -> j` (`i < j`) exists whenever rules `i` and `j` share an affected longhand property
/// and can match the same element at equal specificity (or via shorthand/longhand interaction).
/// No factoring or reordering pass may cross a CSDG edge.
struct CascadeDependencyGraph: Sendable {
    private let ruleCount: Int
    /// For each rule index `i`, maps affected longhand property -> sorted list of later conflicting rule indices `j > i`.
    private var forwardConflicts: [[String: [Int]]]
    /// For each rule index `j`, maps affected longhand property -> sorted list of earlier conflicting rule indices `i < j`.
    private var backwardConflicts: [[String: [Int]]]

    init(rules: [CSSFlatRule], matchWitnesses: [Set<UInt64>]?) {
        self.ruleCount = rules.count
        var fwd: [[String: [Int]]] = Array(repeating: [:], count: rules.count)
        var bwd: [[String: [Int]]] = Array(repeating: [:], count: rules.count)

        var propToRules: [String: [Int]] = [:]
        for (idx, rule) in rules.enumerated() {
            var seenProps: Set<String> = []
            for decl in rule.declarations {
                for lh in decl.affectedLonghands where seenProps.insert(lh).inserted {
                    propToRules[lh, default: []].append(idx)
                }
            }
        }

        let specs = rules.map { $0.selector.flattenedList.map(\.specificity) }

        for (prop, indices) in propToRules where indices.count >= 2 {
            for aPos in 0 ..< indices.count {
                let i = indices[aPos]
                for bPos in (aPos + 1) ..< indices.count {
                    let j = indices[bPos]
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

    /// True iff moving declarations touching `properties` from rule `ruleIndex` to `targetIndex`
    /// violates zero cascade ordering dependencies.
    func canPlace(ruleIndex: Int, at targetIndex: Int, properties: Set<String>) -> Bool {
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

    /// Finds a valid insertion position `k` in `0 ... ruleCount` where every rule in `indices` can safely
    /// extract declarations touching `properties`, or `nil` if no single position is cascade-safe.
    func validPlacement(for indices: [Int], properties: Set<String>) -> Int? {
        guard let first = indices.min(), let last = indices.max() else { return nil }
        for candidate in first ... last
        where indices.allSatisfy({ canPlace(ruleIndex: $0, at: candidate, properties: properties) }) {
            return candidate
        }
        return nil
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
