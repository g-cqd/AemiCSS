public import AemiCSS
public import AemiHTML
internal import AemiKernel

/// Flat, indexed view of an `AemiHTML.HTMLDocument` enabling Stylo/Servo-style fast right-to-left
/// CSS selector matching with:
/// 1. Rightmost-compound selector bucketing (`byID`, `byClass`, `byTag` — eliminates O(|E|) scans on combinators).
/// 2. 64-bit ancestor Bloom filters (`AemiKernel.BloomFilter64`) giving O(1) rejection of descendant/child chains.
/// 3. Single-pass `style="..."` attribute harvesting for sound dead-variable & at-rule pruning.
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
        /// 64-bit Bloom filter of all ancestor elements' tags, classes, and IDs (excluding self).
        internal let ancestorBloom: BloomFilter64
    }

    private enum BloomNS {
        static let tag: UInt8 = 1
        static let cls: UInt8 = 2
        static let id: UInt8 = 3
    }

    public let elements: [ElementRecord]
    public let byTag: [String: [Int]]
    public let byClass: [String: [Int]]
    public let byID: [String: [Int]]
    public let classFrequencies: [String: Int]
    /// All non-empty inline `style="..."` attribute values present in the document.
    public let inlineStyleValues: [String]

    /// Indexes every element node of `document` in a single `O(E)` preorder pass.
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
        var selfBlooms: [BloomFilter64] = []
        selfBlooms.reserveCapacity(rawNodes.count)
        var tagBuckets: [String: [Int]] = [:]
        var classBuckets: [String: [Int]] = [:]
        var idBuckets: [String: [Int]] = [:]
        var classCounts: [String: Int] = [:]
        var inlineStyles: [String] = []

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
                } else if name == "style", !value.isEmpty {
                    inlineStyles.append(value)
                }
            }

            let parentNode = document.parent(node)
            let parentIdx = parentNode.isNone ? -1 : (nodeToElem[parentNode] ?? -1)
            let prevSib = Self.adjacentElement(in: document, from: node, forward: false)
            let nextSib = Self.adjacentElement(in: document, from: node, forward: true)
            let prevIdx = prevSib.isNone ? -1 : (nodeToElem[prevSib] ?? -1)

            // Preorder guarantees parentIdx < idx, so ancestorBloom builds in O(1) per element.
            let ancestorBloom: BloomFilter64 =
                parentIdx >= 0
                ? records[parentIdx].ancestorBloom.union(selfBlooms[parentIdx])
                : BloomFilter64()

            var ownBloom = BloomFilter64()
            ownBloom.insert(tag, namespace: BloomNS.tag)
            if let elemID { ownBloom.insert(elemID, namespace: BloomNS.id) }
            for cls in classSet { ownBloom.insert(cls, namespace: BloomNS.cls) }
            selfBlooms.append(ownBloom)

            records.append(
                ElementRecord(
                    tag: tag,
                    id: elemID,
                    classes: classSet,
                    attributes: attrMap,
                    parent: parentIdx,
                    prevElementSibling: prevIdx,
                    isFirstChild: prevSib.isNone,
                    isLastChild: nextSib.isNone,
                    ancestorBloom: ancestorBloom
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
        self.inlineStyleValues = inlineStyles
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
        switch selector {
            case .list(let items):
                var set = RoaringBitmap()
                for item in items {
                    for idx in matchedElements(for: item) { set.insert(UInt32(idx)) }
                }
                var out: [Int] = []
                out.reserveCapacity(set.cardinality)
                set.forEach { out.append(Int($0)) }
                return out
            default:
                let candidates = candidateElements(for: selector)
                let reqBloom = Self.requiredAncestorBloom(for: selector)
                if reqBloom.isEmpty {
                    return candidates.filter { matches(selector, elementIndex: $0) }
                }
                return candidates.filter { idx in
                    elements[idx].ancestorBloom.mightContainAll(reqBloom)
                        && matches(selector, elementIndex: idx)
                }
        }
    }

    /// Returns a `RoaringBitmap` of all matching element indices for `selector`.
    func matchedBitmap(for selector: CSSSelector) -> RoaringBitmap {
        var bm = RoaringBitmap()
        for idx in matchedElements(for: selector) { bm.insert(UInt32(idx)) }
        return bm
    }

    /// True iff at least one element in this document matches `selector`.
    public func matchesAny(_ selector: CSSSelector) -> Bool {
        switch selector {
            case .list(let items):
                return items.contains { matchesAny($0) }
            default:
                let reqBloom = Self.requiredAncestorBloom(for: selector)
                for idx in candidateElements(for: selector) {
                    if !reqBloom.isEmpty, !elements[idx].ancestorBloom.mightContainAll(reqBloom) {
                        continue
                    }
                    if matches(selector, elementIndex: idx) { return true }
                }
                return false
        }
    }

    /// Extracts the tightest candidate bucket from the rightmost compound selector (Stylo/Servo style),
    /// eliminating full-DOM scans for descendant, child, and sibling combinators.
    private func candidateElements(for selector: CSSSelector) -> [Int] {
        switch selector {
            case .class(let token):
                return byClass[token.name] ?? []
            case .id(let idName):
                return byID[idName] ?? []
            case .element(let tag):
                return byTag[tag.lowercased()] ?? []
            case .root:
                return byTag["html"] ?? (elements.isEmpty ? [] : [0])
            case .combined(_, _, let rhs):
                return candidateElements(for: rhs)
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

    /// Computes a 64-bit Bloom filter of tag/class/ID hashes that MUST appear on some ancestor
    /// of any element matching `selector` (for `.descendant` and `.child` combinators).
    private static func requiredAncestorBloom(for selector: CSSSelector) -> BloomFilter64 {
        var filter = BloomFilter64()
        collectRequiredAncestors(selector, into: &filter)
        return filter
    }

    private static func collectRequiredAncestors(_ selector: CSSSelector, into filter: inout BloomFilter64) {
        guard case .combined(let lhs, let comb, _) = selector else { return }
        if comb == .descendant || comb == .child {
            collectSelfFilter(lhs, into: &filter)
        }
        collectRequiredAncestors(lhs, into: &filter)
    }

    private static func collectSelfFilter(_ selector: CSSSelector, into filter: inout BloomFilter64) {
        switch selector {
            case .element(let tag):
                filter.insert(tag.lowercased(), namespace: BloomNS.tag)
            case .class(let token):
                filter.insert(token.name, namespace: BloomNS.cls)
            case .id(let idName):
                filter.insert(idName, namespace: BloomNS.id)
            case .compound(let parts):
                for p in parts { collectSelfFilter(p, into: &filter) }
            case .combined(_, _, let rhs):
                collectSelfFilter(rhs, into: &filter)
            default:
                break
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
