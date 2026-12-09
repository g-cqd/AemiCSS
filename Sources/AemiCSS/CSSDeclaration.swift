/// A single canonicalized CSS property declaration (`property: value[!important]`).
public struct CSSDeclaration: Sendable, Hashable {
    public let property: String
    public let value: String
    public let isImportant: Bool
    public let sourceLocation: CSSSourceLocation?
    public let colorValue: CSSColor?
    public let unvalidatedLiteral: String?

    public init(
        property: String,
        value: String,
        isImportant: Bool = false,
        sourceLocation: CSSSourceLocation? = nil,
        colorValue: CSSColor? = nil,
        unvalidatedLiteral: String? = nil
    ) {
        self.property = property
        self.value = value
        self.isImportant = isImportant
        self.sourceLocation = sourceLocation
        self.colorValue = colorValue
        self.unvalidatedLiteral = unvalidatedLiteral
    }

    public var cssText: String {
        isImportant ? "\(property):\(value)!important" : "\(property):\(value)"
    }

    /// Equality and hashing ignore source location so identical declarations merge cleanly.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.property == rhs.property && lhs.value == rhs.value && lhs.isImportant == rhs.isImportant
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(property)
        hasher.combine(value)
        hasher.combine(isImportant)
    }
}
