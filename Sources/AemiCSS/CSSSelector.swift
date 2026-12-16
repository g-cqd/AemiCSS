/// CSS selector specificity tuple `(a: IDs, b: classes/attributes/pseudo-classes, c: elements/pseudo-elements)`.
public struct CSSSpecificity: Sendable, Hashable, Comparable {
    public let ids: Int
    public let classes: Int
    public let elements: Int

    public init(ids: Int = 0, classes: Int = 0, elements: Int = 0) {
        self.ids = ids
        self.classes = classes
        self.elements = elements
    }

    public static let zero = Self()

    public static func + (lhs: Self, rhs: Self) -> Self {
        Self(ids: lhs.ids + rhs.ids, classes: lhs.classes + rhs.classes, elements: lhs.elements + rhs.elements)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.ids != rhs.ids { return lhs.ids < rhs.ids }
        if lhs.classes != rhs.classes { return lhs.classes < rhs.classes }
        return lhs.elements < rhs.elements
    }
}

/// Combinator linking two selector components.
public enum CSSCombinator: String, Sendable, Hashable {
    case descendant = " "
    case child = ">"
    case nextSibling = "+"
    case subsequentSibling = "~"
}

/// General sibling CSS combinator (`lhs ~ rhs`).
infix operator ~ : AdditionPrecedence

/// Strongly typed, composable CSS selector AST supporting specificity calculation and class rewriting.
public indirect enum CSSSelector: Sendable, Hashable {
    case universal
    case root
    case element(String)
    case `class`(CSSClass)
    case id(String)
    case attribute(name: String, equals: String?)
    case pseudoClass(String)
    case pseudoElement(String)
    case not(CSSSelector)
    case `is`([CSSSelector])
    case `where`([CSSSelector])
    case compound([CSSSelector])
    case combined(CSSSelector, CSSCombinator, CSSSelector)
    case list([CSSSelector])
    case raw(String, CSSSourceLocation?)

    public static func attr(_ name: String, equals value: String? = nil) -> Self {
        .attribute(name: name, equals: value)
    }

    public static func raw(_ text: String, fileID: String = #fileID, line: Int = #line) -> Self {
        .raw(text, CSSSourceLocation(fileID: fileID, line: line))
    }

    /// Child combinator (`lhs > rhs`), distributing cleanly across any `.list(...)` operands.
    public static func > (lhs: Self, rhs: Self) -> Self { lhs.combining(.child, rhs) }
    /// Adjacent sibling combinator (`lhs + rhs`), distributing cleanly across any `.list(...)` operands.
    public static func + (lhs: Self, rhs: Self) -> Self { lhs.combining(.nextSibling, rhs) }
    /// General sibling combinator (`lhs ~ rhs`), distributing cleanly across any `.list(...)` operands.
    public static func ~ (lhs: Self, rhs: Self) -> Self { lhs.combining(.subsequentSibling, rhs) }
    /// Descendant combinator (`lhs rhs`), distributing cleanly across any `.list(...)` operands.
    public static func >> (lhs: Self, rhs: Self) -> Self { lhs.combining(.descendant, rhs) }

    /// Chainable left-associative combinator helper that distributes over `.list(...)` on either side
    /// so `.list([a, b]) >> c` produces `.list([a >> c, b >> c])` instead of the broken `a, b c`.
    public func combining(_ combinator: CSSCombinator, _ rhs: Self) -> Self {
        let lhsItems = flattenedList
        let rhsItems = rhs.flattenedList
        if lhsItems.count == 1, rhsItems.count == 1 {
            return .combined(lhsItems[0], combinator, rhsItems[0])
        }
        var out: [CSSSelector] = []
        out.reserveCapacity(lhsItems.count * rhsItems.count)
        for l in lhsItems {
            for r in rhsItems {
                out.append(.combined(l, combinator, r))
            }
        }
        return .list(out)
    }
    public func descendant(_ rhs: Self) -> Self { combining(.descendant, rhs) }
    public func child(_ rhs: Self) -> Self { combining(.child, rhs) }
    public func adjacent(_ rhs: Self) -> Self { combining(.nextSibling, rhs) }
    public func sibling(_ rhs: Self) -> Self { combining(.subsequentSibling, rhs) }

    /// Appends a compound qualifier (pseudo-class, pseudo-element, class, or attribute) to this selector.
    public func appending(_ qualifier: CSSSelector) -> CSSSelector {
        switch self {
            case .list(let items):
                return .list(items.map { $0.appending(qualifier) })
            case .compound(let parts):
                return .compound(parts + [qualifier])
            default:
                return .compound([self, qualifier])
        }
    }

    /// Computes W3C Selectors Level 4 specificity (for a selector list, returns the maximum).
    public var specificity: CSSSpecificity {
        switch self {
            case .universal, .where: return .zero
            case .root, .class, .attribute, .pseudoClass: return CSSSpecificity(classes: 1)
            case .element, .pseudoElement: return CSSSpecificity(elements: 1)
            case .id: return CSSSpecificity(ids: 1)
            case .not(let inner): return inner.specificity
            case .is(let items), .list(let items):
                return items.map(\.specificity).max() ?? .zero
            case .compound(let parts):
                return parts.reduce(.zero) { $0 + $1.specificity }
            case .combined(let a, _, let b):
                return a.specificity + b.specificity
            case .raw(let text, _):
                return Self.estimateRawSpecificity(text)
        }
    }

    /// Collects all typed `CSSClass` tokens referenced by this selector.
    public func referencedClasses(into out: inout Set<CSSClass>) {
        switch self {
            case .class(let token):
                out.insert(token)
            case .not(let inner):
                inner.referencedClasses(into: &out)
            case .is(let items), .where(let items), .compound(let items), .list(let items):
                for item in items { item.referencedClasses(into: &out) }
            case .combined(let a, _, let b):
                a.referencedClasses(into: &out)
                b.referencedClasses(into: &out)
            default:
                break
        }
    }

    /// Splits a `.list(...)` into individual complex selectors.
    public var flattenedList: [CSSSelector] {
        switch self {
            case .list(let items): items.flatMap(\.flattenedList)
            default: [self]
        }
    }

    /// Serializes this selector, optionally mapping `CSSClass` tokens to compacted release names.
    public func render(classMap: [CSSClass: String] = [:]) -> String {
        switch self {
            case .universal: return "*"
            case .root: return ":root"
            case .element(let tag): return tag
            case .class(let token):
                let resolved = token.preserveName ? token.name : (classMap[token] ?? token.name)
                return ".\(resolved)"
            case .id(let ident): return "#\(ident)"
            case .attribute(let name, let equals):
                if let equals {
                    let simple = equals.unicodeScalars.allSatisfy {
                        ($0.value >= 65 && $0.value <= 90)
                            || ($0.value >= 97 && $0.value <= 122)
                            || ($0.value >= 48 && $0.value <= 57)
                            || $0 == "-" || $0 == "_"
                    }
                    return simple ? "[\(name)=\(equals)]" : "[\(name)=\"\(equals)\"]"
                }
                return "[\(name)]"
            case .pseudoClass(let name): return ":\(name)"
            case .pseudoElement(let name): return "::\(name)"
            case .not(let inner): return ":not(\(inner.render(classMap: classMap)))"
            case .is(let items): return ":is(\(items.map { $0.render(classMap: classMap) }.joined(separator: ",")))"
            case .where(let items):
                return ":where(\(items.map { $0.render(classMap: classMap) }.joined(separator: ",")))"
            case .compound(let parts):
                return parts.map { $0.render(classMap: classMap) }.joined()
            case .combined(let a, let comb, let b):
                return "\(a.render(classMap: classMap))\(comb.rawValue)\(b.render(classMap: classMap))"
            case .list(let items):
                return items.map { $0.render(classMap: classMap) }.joined(separator: ",")
            case .raw(let text, _):
                return text
        }
    }

    private static func estimateRawSpecificity(_ raw: String) -> CSSSpecificity {
        var ids = 0
        var classes = 0
        var elements = 0
        var i = raw.startIndex
        while i < raw.endIndex {
            let ch = raw[i]
            if ch == "#" {
                ids += 1
            } else if ch == "." || ch == "[" {
                classes += 1
            } else if ch == ":" {
                let next = raw.index(after: i)
                if next < raw.endIndex, raw[next] == ":" {
                    elements += 1
                    i = next
                } else {
                    classes += 1
                }
            }
            i = raw.index(after: i)
        }
        return CSSSpecificity(ids: ids, classes: classes, elements: elements)
    }
}
