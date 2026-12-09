public import AemiCSS
public import AemiHTML

/// Flat, indexed view of an `AemiHTML.HTMLDocument` enabling fast right-to-left CSS selector matching
/// without recursive walks or repeated string allocations.
public struct DOMIndex: Sendable {
    public struct ElementRecord: Sendable {
        public let tag: String
        public let id: String?
        public let classes: Set<String>
        public let attributes: [String: String]
        public let parent: Int
        public let prevElementSibling: Int
        public let isFirstChild: Bool
        public let isLastChild: Bool
    }

    public let elements: [ElementRecord]
    public let byTag: [String: [Int]]
    public let byClass: [String: [Int]]
    public let byID: [String: [Int]]
    public let classFrequencies: [String: Int]

    /// Indexes every element node of `document` in a single `O(E)` pass.
    public init(document: HTMLDocument) {
        var nodeToElem: [HTMLDocument.Node: Int] = [:]
        var rawNodes: [HTMLDocument.Node] = []
        for node in document.descendants(of: document.root) where document.kind(node) == .element {
            let idx = rawNodes.count
            nodeToElem[node] = idx
            rawNodes.append(node)
        }

        var records: [ElementRecord] = []
        records.reserveCapacity(rawNodes.count)
        var tagBuckets: [String: [Int]] = [:]
        var classBuckets: [String: [Int]] = [:]
        var idBuckets: [String: [Int]] = [:]
        var classCounts: [String: Int] = [:]

        for (idx, node) in rawNodes.enumerated() {
            let tag = String(decoding: document.name(node), as: UTF8.self).lowercased()
            var attrMap: [String: String] = [:]
            var classSet: Set<String> = []
            var elemID: String?

            for attr in document.attributes(of: node) {
                let name = String(decoding: attr.name, as: UTF8.self).lowercased()
                let value = String(decoding: attr.value, as: UTF8.self)
                attrMap[name] = value
                if name == "id", !value.isEmpty {
                    elemID = value
                } else if name == "class" {
                    for part in value.split(whereSeparator: \.isWhitespace) {
                        let cls = String(part)
                        if classSet.insert(cls).inserted {
                            classCounts[cls, default: 0] += 1
                        }
                    }
                }
            }

            let parentNode = document.parent(node)
            let parentIdx = parentNode.isNone ? -1 : (nodeToElem[parentNode] ?? -1)
            let prevSib = Self.adjacentElement(in: document, from: node, forward: false)
            let nextSib = Self.adjacentElement(in: document, from: node, forward: true)
            let prevIdx = prevSib.isNone ? -1 : (nodeToElem[prevSib] ?? -1)

            records.append(
                ElementRecord(
                    tag: tag,
                    id: elemID,
                    classes: classSet,
                    attributes: attrMap,
                    parent: parentIdx,
                    prevElementSibling: prevIdx,
                    isFirstChild: prevSib.isNone,
                    isLastChild: nextSib.isNone
                )
            )
            tagBuckets[tag, default: []].append(idx)
            if let elemID { idBuckets[elemID, default: []].append(idx) }
            for cls in classSet { classBuckets[cls, default: []].append(idx) }
        }

        self.elements = records
        self.byTag = tagBuckets
        self.byClass = classBuckets
        self.byID = idBuckets
        self.classFrequencies = classCounts
    }

    private static func adjacentElement(
        in document: HTMLDocument,
        from node: HTMLDocument.Node,
        forward: Bool
    ) -> HTMLDocument.Node {
        var cursor = forward ? document.nextSibling(node) : document.previousSibling(node)
        while !cursor.isNone, document.kind(cursor) != .element {
            cursor = forward ? document.nextSibling(cursor) : document.previousSibling(cursor)
        }
        return cursor
    }

    /// Returns indices of all elements matching `selector` (conservatively matching dynamic pseudo states).
    public func matchedElements(for selector: CSSSelector) -> [Int] {
        var matched: Set<Int> = []
        for single in selector.flattenedList {
            for idx in candidates(for: single) where matches(single, elementIndex: idx) {
                matched.insert(idx)
            }
        }
        return matched.sorted()
    }

    /// True iff `selector` matches at least one element in this document.
    public func matchesAny(_ selector: CSSSelector) -> Bool {
        for single in selector.flattenedList {
            for idx in candidates(for: single) where matches(single, elementIndex: idx) {
                return true
            }
        }
        return false
    }

    private func candidates(for selector: CSSSelector) -> [Int] {
        switch selector {
            case .combined(_, _, let rhs):
                return candidates(for: rhs)
            case .class(let token):
                return byClass[token.name] ?? []
            case .id(let idName):
                return byID[idName] ?? []
            case .element(let tag):
                return byTag[tag.lowercased()] ?? []
            case .root:
                return byTag["html"] ?? (elements.isEmpty ? [] : [0])
            case .compound(let parts):
                var best: [Int]?
                for part in parts {
                    switch part {
                        case .id(let idName):
                            let list = byID[idName] ?? []
                            if best == nil || list.count < (best?.count ?? Int.max) { best = list }
                        case .class(let token):
                            let list = byClass[token.name] ?? []
                            if best == nil || list.count < (best?.count ?? Int.max) { best = list }
                        case .element(let tag):
                            let list = byTag[tag.lowercased()] ?? []
                            if best == nil || list.count < (best?.count ?? Int.max) { best = list }
                        default:
                            break
                    }
                }
                return best ?? Array(elements.indices)
            default:
                return Array(elements.indices)
        }
    }

    public func matches(_ selector: CSSSelector, elementIndex idx: Int) -> Bool {
        guard idx >= 0, idx < elements.count else { return false }
        let elem = elements[idx]
        switch selector {
            case .universal:
                return true
            case .root:
                return elem.parent < 0 || elem.tag == "html"
            case .element(let tag):
                return elem.tag == tag.lowercased()
            case .class(let token):
                return elem.classes.contains(token.name)
            case .id(let idName):
                return elem.id == idName
            case .attribute(let name, let equals):
                guard let actual = elem.attributes[name.lowercased()] else { return false }
                return equals == nil || actual == equals
            case .pseudoClass(let name):
                switch name.lowercased() {
                    case "first-child": return elem.isFirstChild
                    case "last-child": return elem.isLastChild
                    case "root": return elem.parent < 0 || elem.tag == "html"
                    default: return true  // dynamic states (:hover, :focus-visible, etc.) matched conservatively
                }
            case .pseudoElement:
                return true
            case .not(let inner):
                return !inner.flattenedList.contains { matches($0, elementIndex: idx) }
            case .is(let items), .where(let items), .list(let items):
                return items.contains { matches($0, elementIndex: idx) }
            case .compound(let parts):
                return parts.allSatisfy { matches($0, elementIndex: idx) }
            case .combined(let lhs, let combinator, let rhs):
                guard matches(rhs, elementIndex: idx) else { return false }
                switch combinator {
                    case .child:
                        return elem.parent >= 0 && matches(lhs, elementIndex: elem.parent)
                    case .descendant:
                        return matchesChain(startingAt: elem.parent, selector: lhs, step: \.parent)
                    case .nextSibling:
                        return elem.prevElementSibling >= 0 && matches(lhs, elementIndex: elem.prevElementSibling)
                    case .subsequentSibling:
                        return matchesChain(
                            startingAt: elem.prevElementSibling,
                            selector: lhs,
                            step: \.prevElementSibling
                        )
                }
            case .raw:
                return true  // conservative for unparsed raw selectors
        }
    }

    private func matchesChain(
        startingAt first: Int,
        selector: CSSSelector,
        step: KeyPath<ElementRecord, Int>
    ) -> Bool {
        var cursor = first
        while cursor >= 0 {
            if matches(selector, elementIndex: cursor) { return true }
            cursor = elements[cursor][keyPath: step]
        }
        return false
    }
}
