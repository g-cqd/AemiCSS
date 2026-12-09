/// OptionSet of logical and physical CSS box edges (SwiftUI-style edge parameter for
/// `.padding(...)`, `.margin(...)`, `.inset(...)`, and `.border(...)`).
public struct CSSEdge: OptionSet, Sendable, Hashable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let blockStart = Self(rawValue: 1 << 0)
    public static let blockEnd = Self(rawValue: 1 << 1)
    public static let inlineStart = Self(rawValue: 1 << 2)
    public static let inlineEnd = Self(rawValue: 1 << 3)
    public static let top = Self(rawValue: 1 << 4)
    public static let right = Self(rawValue: 1 << 5)
    public static let bottom = Self(rawValue: 1 << 6)
    public static let left = Self(rawValue: 1 << 7)

    public static let block: Self = [.blockStart, .blockEnd]
    public static let inline: Self = [.inlineStart, .inlineEnd]
    public static let all: Self = [.block, .inline]

    /// Expands this edge set into canonical CSS property suffixes (using logical shorthands where exact).
    func propertyNames(prefix: String) -> [String] {
        if self == .all { return [prefix] }
        var remaining = self
        var props: [String] = []
        if remaining.contains(.block) {
            props.append("\(prefix)-block")
            remaining.subtract(.block)
        }
        if remaining.contains(.inline) {
            props.append("\(prefix)-inline")
            remaining.subtract(.inline)
        }
        let singles: [(CSSEdge, String)] = [
            (.blockStart, "block-start"), (.blockEnd, "block-end"),
            (.inlineStart, "inline-start"), (.inlineEnd, "inline-end"),
            (.top, "top"), (.right, "right"), (.bottom, "bottom"), (.left, "left")
        ]
        for (edge, suffix) in singles where remaining.contains(edge) {
            let physicalInset =
                prefix == "inset" && (edge == .top || edge == .right || edge == .bottom || edge == .left)
            props.append(physicalInset ? suffix : "\(prefix)-\(suffix)")
        }
        return props
    }
}

/// Logical or physical axis parameter for `.overflow(...)`, `.gap(...)`, `.minSize(...)`, `.scrollPadding(...)`.
public enum CSSAxis: String, Sendable, Hashable {
    case x
    case y
    case block
    case inline
    case row
    case column
}
