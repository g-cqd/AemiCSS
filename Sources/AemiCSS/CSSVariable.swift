/// A validated or string-expressible CSS custom property identifier (`--name`).
public struct CSSVariableName: Sendable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String
    public let sourceLocation: CSSSourceLocation?

    public init(_ rawValue: String, fileID: String = #fileID, line: Int = #line) {
        self.rawValue = rawValue
        self.sourceLocation = CSSSourceLocation(fileID: fileID, line: line)
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
        self.sourceLocation = nil
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue == rhs.rawValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue)
    }

    /// True iff `rawValue` conforms to `--<valid-css-ident>`.
    public var isValid: Bool {
        guard rawValue.hasPrefix("--"), rawValue.count > 2 else { return false }
        return rawValue.dropFirst(2)
            .allSatisfy { ch in
                ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "-")
            }
    }

    /// Walks every `var(--name...)` reference in `value`, invoking `transform(name)` and returning
    /// the rewritten string (when `transform` returns `nil`, the original name is kept).
    public static func rewriteReferences(in value: String, transform: (String) -> String?) -> String {
        guard value.contains("var(--") else { return value }
        var out = ""
        var i = value.startIndex
        while i < value.endIndex {
            if value[i...].hasPrefix("var(--") {
                out.append("var(")
                let start = value.index(i, offsetBy: 4)
                var end = start
                while end < value.endIndex {
                    let ch = value[end]
                    if ch == "," || ch == ")" || ch.isWhitespace { break }
                    end = value.index(after: end)
                }
                let rawName = String(value[start ..< end])
                out.append(transform(rawName) ?? rawName)
                i = end
            } else {
                out.append(value[i])
                i = value.index(after: i)
            }
        }
        return out
    }

    /// Extracts all `--name` custom property identifiers referenced inside `var(--name...)` calls.
    public static func extractReferences(in value: String) -> [String] {
        var refs: [String] = []
        _ = rewriteReferences(in: value) { name in
            if !name.isEmpty { refs.append(name) }
            return nil
        }
        return refs
    }
}

/// A phantom-typed CSS custom property (`--name`) bound to its expected `CSSValue` domain.
public struct CSSVariable<Value: CSSValue>: Sendable, Hashable {
    public let name: CSSVariableName

    public init(_ name: CSSVariableName) {
        self.name = name
    }

    public init(_ rawName: String, fileID: String = #fileID, line: Int = #line) {
        self.name = CSSVariableName(rawName, fileID: fileID, line: line)
    }

    /// Canonical `var(--name)` or `var(--name, fallback)` reference text.
    public func reference(fallback: Value? = nil) -> String {
        if let fallback {
            return "var(\(name.rawValue),\(fallback.cssText))"
        }
        return "var(\(name.rawValue))"
    }
}
