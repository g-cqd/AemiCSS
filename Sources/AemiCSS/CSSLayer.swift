/// Canonical CSS cascade layers ordered from lowest to highest precedence.
public enum CSSLayer: Sendable, Hashable, Comparable {
    case reset
    case tokens
    case base
    case layout
    case components
    case overrides
    case touch
    case print
    case custom(String, rank: Int = 50)

    public var name: String {
        if case .custom(let label, _) = self { return label }
        return Self.builtInMeta[self]?.0 ?? "custom"
    }

    public var rank: Int {
        if case .custom(_, let customRank) = self { return customRank }
        return Self.builtInMeta[self]?.1 ?? 50
    }

    private static let builtInMeta: [CSSLayer: (String, Int)] = [
        .reset: ("reset", 0), .tokens: ("tokens", 1), .base: ("base", 2),
        .layout: ("layout", 3), .components: ("components", 4),
        .overrides: ("overrides", 5), .touch: ("touch", 6), .print: ("print", 7)
    ]

    public static let standardOrder: [Self] = [
        .reset, .tokens, .base, .layout, .components, .overrides, .touch, .print
    ]

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
        return lhs.name < rhs.name
    }
}
