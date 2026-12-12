public import AemiCSS

/// Frequency-ordered deterministic CSS class and custom-property compactor (Pass 4 of RFC-001).
public enum ClassCompactor {
    private static let leadAlphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
    private static let tailAlphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    /// Assigns shortest valid CSS identifiers (`a`..`z`, `A`..`Z`, `aa`..) to non-preserved tokens
    /// ordered descending by total HTML + CSS frequency, skipping `reserved` names.
    public static func buildClassMap(
        tokens: Set<CSSClass>,
        htmlFrequencies: [String: Int],
        cssFrequencies: [CSSClass: Int],
        reserved: Set<String>
    ) -> [CSSClass: String] {
        var blocked = reserved
        for token in tokens where token.preserveName {
            blocked.insert(token.name)
        }

        let compactable = tokens.filter { !$0.preserveName && !reserved.contains($0.name) }
            .sorted { a, b in
                let fa = (htmlFrequencies[a.name] ?? 0) + (cssFrequencies[a] ?? 0)
                let fb = (htmlFrequencies[b.name] ?? 0) + (cssFrequencies[b] ?? 0)
                if fa != fb { return fa > fb }
                return a.name < b.name
            }

        var map: [CSSClass: String] = [:]
        var nextIndex = 0
        for token in compactable {
            var ident = encodeIdentifier(nextIndex)
            nextIndex += 1
            while blocked.contains(ident) {
                ident = encodeIdentifier(nextIndex)
                nextIndex += 1
            }
            blocked.insert(ident)
            map[token] = ident
        }
        return map
    }

    /// Assigns shortest valid `--<ident>` names to custom properties ordered by usage count.
    public static func buildVariableMap(
        variables: [String: Int],
        preserved: Set<String> = []
    ) -> [String: String] {
        let sorted = variables.keys.filter { !preserved.contains($0) }
            .sorted { a, b in
                let fa = variables[a] ?? 0
                let fb = variables[b] ?? 0
                if fa != fb { return fa > fb }
                return a < b
            }
        var map: [String: String] = [:]
        for (idx, raw) in sorted.enumerated() {
            map[raw] = "--\(encodeIdentifier(idx))"
        }
        return map
    }

    /// Deterministic bijective base-52/62 CSS identifier encoder.
    public static func encodeIdentifier(_ index: Int) -> String {
        let leadCount = leadAlphabet.count
        if index < leadCount {
            return String(leadAlphabet[index])
        }
        var value = index - leadCount
        let tailCount = tailAlphabet.count
        var chars: [Character] = []
        repeat {
            chars.append(tailAlphabet[value % tailCount])
            value /= tailCount
        } while value > 0
        let lead = leadAlphabet[value % leadCount]
        return String([lead] + chars.reversed())
    }
}
