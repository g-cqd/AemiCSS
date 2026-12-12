/// Cascade-safe intra-rule declaration canonicalizer for `CSSSerializer`:
/// 1. Exact duplicate longhand elimination (respecting normal vs. `!important` strata).
/// 2. Safe value canonicalization (`#aabbcc` → `#abc`, `0px`/`0rem` → `0` outside `calc()`, `0.5` → `.5`).
/// 3. Logical pair & 4-side physical shorthand synthesis (`margin`, `padding`, `inset`, `*-block`, `*-inline`).
/// 4. Dependency-preserving alphabetical ordering (Kahn's lexicographic topological sort) to maximize
///    LZ77/Brotli/Zstd backward match lengths at zero runtime cost.
enum CSSDeclarationCanonicalizer {
    private static let lengthZeroUnits: Set<String> = [
        "px", "rem", "em", "ex", "ch", "vw", "vh", "dvw", "dvh", "svw", "svh",
        "vi", "vb", "cqi", "cqb", "cqw", "cqh", "pt", "mm", "cm", "in", "pc"
    ]

    /// Properties where `0<unit>` must NOT be stripped (e.g. `flex`, `animation`, custom properties).
    private static let preserveZeroUnitProperties: Set<String> = [
        "flex", "flex-basis", "animation", "animation-duration", "animation-delay",
        "transition", "transition-duration", "transition-delay"
    ]

    static func canonicalize(_ declarations: [CSSDeclaration]) -> [CSSDeclaration] {
        guard !declarations.isEmpty else { return [] }
        let deduped = eliminateExactDuplicates(declarations)
        let normalized = deduped.map(canonicalizeValue)
        let collapsed = synthesizeShorthands(normalized)
        return topologicalAlphabeticalSort(collapsed)
    }

    /// Removes shadowed exact-property declarations within a single rule while never crossing
    /// shorthand/longhand boundaries.
    private static func eliminateExactDuplicates(_ declarations: [CSSDeclaration]) -> [CSSDeclaration] {
        guard declarations.count >= 2 else { return declarations }
        var lastImportantIndex: [String: Int] = [:]
        var lastNormalIndex: [String: Int] = [:]
        for (idx, decl) in declarations.enumerated() {
            if decl.isImportant {
                lastImportantIndex[decl.property] = idx
            } else {
                lastNormalIndex[decl.property] = idx
            }
        }

        // Only drop an earlier declaration for exact `decl.property` if no intervening declaration
        // between `idx` and the winner touches any of `decl.affectedLonghands`.
        var result: [CSSDeclaration] = []
        result.reserveCapacity(declarations.count)
        for (idx, decl) in declarations.enumerated() {
            let prop = decl.property
            if decl.isImportant {
                if let win = lastImportantIndex[prop], win > idx,
                    !hasInterveningConflict(declarations, from: idx + 1, to: win, for: decl)
                {
                    continue
                }
            } else {
                if let imp = lastImportantIndex[prop], imp != idx {
                    // An exact !important declaration on the exact same property always beats a normal one
                    // in the same rule unless it's a custom property with fallback semantics.
                    if !prop.hasPrefix("--") { continue }
                }
                if let win = lastNormalIndex[prop], win > idx,
                    !hasInterveningConflict(declarations, from: idx + 1, to: win, for: decl)
                {
                    continue
                }
            }
            result.append(decl)
        }
        return result
    }

    private static func hasInterveningConflict(
        _ decls: [CSSDeclaration],
        from start: Int,
        to end: Int,
        for target: CSSDeclaration
    ) -> Bool {
        guard start < end else { return false }
        let targetLH = Set(target.affectedLonghands)
        for k in start ..< end {
            let other = decls[k]
            if other.property == target.property { continue }
            if other.isImportant == target.isImportant,
                other.affectedLonghands.contains(where: { targetLH.contains($0) })
            {
                return true
            }
        }
        return false
    }

    private static func canonicalizeValue(_ decl: CSSDeclaration) -> CSSDeclaration {
        guard !decl.property.hasPrefix("--") else { return decl }
        let raw = decl.value
        // Skip strings, URLs, or math functions where zero units are syntactically required.
        if raw.contains("\"") || raw.contains("'") || raw.contains("url(") {
            return decl
        }
        let allowZeroStrip =
            !preserveZeroUnitProperties.contains(decl.property)
            && !raw.contains("calc(") && !raw.contains("min(")
            && !raw.contains("max(") && !raw.contains("clamp(")

        let minified = minifyValueTokens(raw, stripZeroUnits: allowZeroStrip)
        guard minified != raw else { return decl }
        return CSSDeclaration(
            property: decl.property,
            value: minified,
            isImportant: decl.isImportant,
            sourceLocation: decl.sourceLocation,
            colorValue: decl.colorValue,
            unvalidatedLiteral: decl.unvalidatedLiteral
        )
    }

    private static func minifyValueTokens(_ value: String, stripZeroUnits: Bool) -> String {
        let parts = value.split(separator: " ", omittingEmptySubsequences: true)
        guard !parts.isEmpty else { return value }
        var out: [String] = []
        out.reserveCapacity(parts.count)
        for part in parts {
            var token = String(part)
            token = shortenHexToken(token)
            token = minifyNumericToken(token, stripZeroUnits: stripZeroUnits)
            out.append(token)
        }
        return out.joined(separator: " ")
    }

    private static func shortenHexToken(_ token: String) -> String {
        guard token.hasPrefix("#"), token.count == 7 else { return token }
        let lower = token.lowercased()
        let chars = Array(lower.dropFirst())
        guard chars.allSatisfy(\.isHexDigit) else { return token }
        if chars[0] == chars[1], chars[2] == chars[3], chars[4] == chars[5] {
            return "#\(chars[0])\(chars[2])\(chars[4])"
        }
        return lower
    }

    private static func minifyNumericToken(_ token: String, stripZeroUnits: Bool) -> String {
        // Parse optional sign + digits/dot + trailing unit.
        let bytes = Array(token.utf8)
        guard !bytes.isEmpty else { return token }
        var idx = 0
        var negative = false
        if bytes[idx] == 45 {  // '-'
            negative = true
            idx += 1
        } else if bytes[idx] == 43 {  // '+'
            idx += 1
        }
        let numStart = idx
        var sawDigit = false
        var sawDot = false
        while idx < bytes.count {
            let b = bytes[idx]
            if b >= 48 && b <= 57 {
                sawDigit = true
                idx += 1
            } else if b == 46 && !sawDot {
                sawDot = true
                idx += 1
            } else {
                break
            }
        }
        guard sawDigit else { return token }
        let numSlice = String(decoding: bytes[numStart ..< idx], as: UTF8.self)
        let unit = String(decoding: bytes[idx...], as: UTF8.self).lowercased()

        // Only simplify pure numeric or known unit tokens (never e.g. `1px/2` or `0.5s,`).
        if !unit.isEmpty, !unit.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "%") }) {
            return token
        }

        // Normalize decimal representation (strip trailing fractional zeros & leading zero before '.').
        var normNum = numSlice
        if sawDot {
            while normNum.hasSuffix("0") { normNum.removeLast() }
            if normNum.hasSuffix(".") { normNum.removeLast() }
        }
        while normNum.count > 1 && normNum.hasPrefix("0") && !normNum.hasPrefix("0.") {
            normNum.removeFirst()
        }
        let isZero = normNum == "0" || normNum == ".0" || normNum.isEmpty
        if isZero {
            if stripZeroUnits && (unit.isEmpty || lengthZeroUnits.contains(unit)) {
                return "0"
            }
            return "0\(unit)"
        }
        if normNum.hasPrefix("0.") {
            normNum.removeFirst()
        }
        return (negative ? "-" : "") + normNum + unit
    }

    private static func synthesizeShorthands(_ decls: [CSSDeclaration]) -> [CSSDeclaration] {
        guard decls.count >= 2 else { return decls }
        var current = decls

        // 4-side physical shorthands (only when all 4 are present, same stratum, and unconflicted).
        let quads: [(shorthand: String, parts: [String])] = [
            ("margin", ["margin-top", "margin-right", "margin-bottom", "margin-left"]),
            ("padding", ["padding-top", "padding-right", "padding-bottom", "padding-left"]),
            ("inset", ["top", "right", "bottom", "left"])
        ]
        for quad in quads {
            current = collapseQuad(current, shorthand: quad.shorthand, parts: quad.parts)
        }

        // 2-side logical shorthands.
        let pairs: [(shorthand: String, start: String, end: String)] = [
            ("margin-block", "margin-block-start", "margin-block-end"),
            ("margin-inline", "margin-inline-start", "margin-inline-end"),
            ("padding-block", "padding-block-start", "padding-block-end"),
            ("padding-inline", "padding-inline-start", "padding-inline-end"),
            ("inset-block", "inset-block-start", "inset-block-end"),
            ("inset-inline", "inset-inline-start", "inset-inline-end")
        ]
        for pair in pairs {
            current = collapsePair(current, shorthand: pair.shorthand, start: pair.start, end: pair.end)
        }
        return current
    }

    private static func collapseQuad(
        _ decls: [CSSDeclaration],
        shorthand: String,
        parts: [String]
    ) -> [CSSDeclaration] {
        var indices: [Int] = []
        for p in parts {
            let matches = decls.indices.filter { decls[$0].property == p }
            guard matches.count == 1 else { return decls }
            indices.append(matches[0])
        }
        let imp = decls[indices[0]].isImportant
        guard indices.allSatisfy({ decls[$0].isImportant == imp }) else { return decls }

        let indexSet = Set(indices)
        let partSet = Set(parts)
        // Refuse if any other declaration in the rule touches any of these longhands.
        for idx in decls.indices where !indexSet.contains(idx) {
            if decls[idx].affectedLonghands.contains(where: { partSet.contains($0) }) {
                return decls
            }
        }

        let vals = indices.map { decls[$0].value }
        let compactVal: String
        if vals[0] == vals[1] && vals[1] == vals[2] && vals[2] == vals[3] {
            compactVal = vals[0]
        } else if vals[0] == vals[2] && vals[1] == vals[3] {
            compactVal = "\(vals[0]) \(vals[1])"
        } else if vals[1] == vals[3] {
            compactVal = "\(vals[0]) \(vals[1]) \(vals[2])"
        } else {
            compactVal = "\(vals[0]) \(vals[1]) \(vals[2]) \(vals[3])"
        }

        let replacement = CSSDeclaration(property: shorthand, value: compactVal, isImportant: imp)
        let insertAt = indices.min() ?? 0
        var out: [CSSDeclaration] = []
        out.reserveCapacity(decls.count - 3)
        for (idx, d) in decls.enumerated() {
            if idx == insertAt { out.append(replacement) }
            if !indexSet.contains(idx) { out.append(d) }
        }
        return out
    }

    private static func collapsePair(
        _ decls: [CSSDeclaration],
        shorthand: String,
        start: String,
        end: String
    ) -> [CSSDeclaration] {
        let sMatches = decls.indices.filter { decls[$0].property == start }
        let eMatches = decls.indices.filter { decls[$0].property == end }
        guard sMatches.count == 1, eMatches.count == 1 else { return decls }
        let sIdx = sMatches[0]
        let eIdx = eMatches[0]
        let imp = decls[sIdx].isImportant
        guard decls[eIdx].isImportant == imp else { return decls }

        let partSet: Set<String> = [start, end]
        for idx in decls.indices where idx != sIdx && idx != eIdx {
            if decls[idx].affectedLonghands.contains(where: { partSet.contains($0) }) {
                return decls
            }
        }

        let sv = decls[sIdx].value
        let ev = decls[eIdx].value
        let compactVal = (sv == ev) ? sv : "\(sv) \(ev)"
        let replacement = CSSDeclaration(property: shorthand, value: compactVal, isImportant: imp)
        let insertAt = min(sIdx, eIdx)
        var out: [CSSDeclaration] = []
        out.reserveCapacity(decls.count - 1)
        for (idx, d) in decls.enumerated() {
            if idx == insertAt { out.append(replacement) }
            if idx != sIdx && idx != eIdx { out.append(d) }
        }
        return out
    }

    /// Dependency-preserving alphabetical sort (Kahn's lexicographic topological sort):
    /// two declarations sharing an affected longhand NEVER swap relative order, while independent
    /// declarations sort alphabetically by property name to maximize Brotli/Zstd LZ77 matches.
    private static func topologicalAlphabeticalSort(_ decls: [CSSDeclaration]) -> [CSSDeclaration] {
        let n = decls.count
        guard n >= 2 else { return decls }

        let lhSets = decls.map { Set($0.affectedLonghands) }
        var inDegree = [Int](repeating: 0, count: n)
        var adj = [[Int]](repeating: [], count: n)

        for i in 0 ..< n {
            for j in (i + 1) ..< n where !lhSets[i].isDisjoint(with: lhSets[j]) {
                adj[i].append(j)
                inDegree[j] += 1
            }
        }

        var available = (0 ..< n).filter { inDegree[$0] == 0 }
        var out: [CSSDeclaration] = []
        out.reserveCapacity(n)

        while !available.isEmpty {
            // Pick lexicographically smallest property name (tie-break by original index).
            var bestPos = 0
            for pos in 1 ..< available.count {
                let a = available[pos]
                let b = available[bestPos]
                if decls[a].property < decls[b].property
                    || (decls[a].property == decls[b].property && a < b)
                {
                    bestPos = pos
                }
            }
            let u = available.remove(at: bestPos)
            out.append(decls[u])
            for v in adj[u] {
                inDegree[v] -= 1
                if inDegree[v] == 0 { available.append(v) }
            }
        }

        return out.count == n ? out : decls
    }
}
