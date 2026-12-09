/// A typed CSS class identifier that can be compacted in release builds or preserved verbatim.
public struct CSSClass: Sendable, Hashable, ExpressibleByStringLiteral, Comparable {
    public let name: String
    public let preserveName: Bool
    public let sourceLocation: CSSSourceLocation?

    public init(_ name: String, preserveName: Bool = false, fileID: String = #fileID, line: Int = #line) {
        self.name = name
        self.preserveName = preserveName
        self.sourceLocation = CSSSourceLocation(fileID: fileID, line: line)
    }

    public init(stringLiteral value: String) {
        self.name = value
        self.preserveName = false
        self.sourceLocation = nil
    }

    public static func preserved(_ name: String, fileID: String = #fileID, line: Int = #line) -> Self {
        Self(name, preserveName: true, fileID: fileID, line: line)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.name == rhs.name && lhs.preserveName == rhs.preserveName
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(preserveName)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.name < rhs.name
    }
}
