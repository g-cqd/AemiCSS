public import AemiCSS

/// Parses CSS selector strings (including combinators, attributes, `:not()`, `:is()`, `:where()`,
/// pseudo-classes, and pseudo-elements) into strongly typed ``CSSSelector`` AST nodes.
public enum CSSSelectorParser {
    private static let maxDepth = 16

    public static func parse(_ raw: String) throws(CSSParseError) -> CSSSelector {
        let tokens = CSSTokenizer.tokenize(raw)
        var stream = TokenStream(stream: tokens)
        return try parseSelectorList(&stream, depth: 0)
    }

    private struct TokenStream {
        let stream: [CSSToken]
        var offset: Int = 0

        var hasMore: Bool { offset < stream.count }
        var current: CSSToken? { offset < stream.count ? stream[offset] : nil }

        mutating func next() -> CSSToken? {
            guard hasMore else { return nil }
            defer { offset += 1 }
            return stream[offset]
        }

        mutating func skipSpace() {
            while case .whitespace? = current { offset += 1 }
        }
    }

    private static func parseSelectorList(_ c: inout TokenStream, depth: Int) throws(CSSParseError) -> CSSSelector {
        guard depth <= maxDepth else { throw .nestingDepthExceeded(maxDepth: maxDepth) }
        var items: [CSSSelector] = []
        c.skipSpace()
        while c.hasMore {
            if case .rParen? = c.current { break }
            items.append(try parseComplexSelector(&c, depth: depth))
            c.skipSpace()
            guard case .comma? = c.current else {
                break
            }
            _ = c.next()
            c.skipSpace()
        }
        guard !items.isEmpty else { throw .malformedSelector("empty selector") }
        return items.count == 1 ? items[0] : .list(items)
    }

    private static func parseComplexSelector(_ c: inout TokenStream, depth: Int) throws(CSSParseError) -> CSSSelector {
        var current = try parseCompoundSelector(&c, depth: depth)
        while c.hasMore {
            var sawSpace = false
            while case .whitespace? = c.current {
                sawSpace = true
                _ = c.next()
            }
            guard let next = c.current else { break }
            if next == .comma || next == .rParen { break }

            let combinator: CSSCombinator
            if case .delim(let ch) = next, ch == 62 || ch == 43 || ch == 126 {  // > + ~
                _ = c.next()
                c.skipSpace()
                combinator = ch == 62 ? .child : (ch == 43 ? .nextSibling : .subsequentSibling)
            } else if sawSpace {
                combinator = .descendant
            } else {
                break
            }
            let rhs = try parseCompoundSelector(&c, depth: depth)
            current = .combined(current, combinator, rhs)
        }
        return current
    }

    private static func parseCompoundSelector(_ c: inout TokenStream, depth: Int) throws(CSSParseError) -> CSSSelector {
        var parts: [CSSSelector] = []
        while let tok = c.current {
            switch tok {
                case .whitespace, .comma, .rParen:
                    return try collapseCompound(parts)
                case .delim(let b) where b == 62 || b == 43 || b == 126:  // > + ~
                    return try collapseCompound(parts)
                case .delim(42):  // *
                    _ = c.next()
                    parts.append(.universal)
                case .ident(let name):
                    _ = c.next()
                    parts.append(.element(name.lowercased()))
                case .delim(46):  // .class
                    _ = c.next()
                    guard case .ident(let cls)? = c.next() else {
                        throw .malformedSelector("expected class name after '.'")
                    }
                    parts.append(.class(CSSClass(cls, preserveName: true)))
                case .hash(let idName):
                    _ = c.next()
                    parts.append(.id(idName))
                case .lBracket:
                    parts.append(try parseAttributeSelector(&c))
                case .colon:
                    parts.append(try parsePseudo(&c, depth: depth))
                default:
                    throw .malformedSelector("unexpected token in selector")
            }
        }
        return try collapseCompound(parts)
    }

    private static func collapseCompound(_ parts: [CSSSelector]) throws(CSSParseError) -> CSSSelector {
        guard !parts.isEmpty else { throw .malformedSelector("empty compound selector") }
        return parts.count == 1 ? parts[0] : .compound(parts)
    }

    private static func parseAttributeSelector(_ c: inout TokenStream) throws(CSSParseError) -> CSSSelector {
        _ = c.next()  // '['
        c.skipSpace()
        guard case .ident(let attrName)? = c.next() else {
            throw .malformedSelector("expected attribute name")
        }
        c.skipSpace()
        var attrValue: String?
        if case .delim(61)? = c.current {  // '='
            _ = c.next()
            c.skipSpace()
            switch c.next() {
                case .string(let s)?: attrValue = s
                case .ident(let s)?: attrValue = s
                default: throw .malformedSelector("expected attribute value")
            }
            c.skipSpace()
        }
        while let tok = c.next(), tok != .rBracket {}
        return .attribute(name: attrName.lowercased(), equals: attrValue)
    }

    private static func parsePseudo(_ c: inout TokenStream, depth: Int) throws(CSSParseError) -> CSSSelector {
        _ = c.next()  // ':'
        let isElement: Bool
        if case .colon? = c.current {
            _ = c.next()
            isElement = true
        } else {
            isElement = false
        }
        guard case .ident(let name)? = c.next() else {
            throw .malformedSelector("expected pseudo identifier")
        }
        let lower = name.lowercased()
        if !isElement, lower == "root" { return .root }
        if case .lParen? = c.current {
            _ = c.next()
            if !isElement, lower == "not" || lower == "is" || lower == "where" {
                let inner = try parseSelectorList(&c, depth: depth + 1)
                if case .rParen? = c.current { _ = c.next() }
                switch lower {
                    case "not": return .not(inner)
                    case "is": return .is(inner.flattenedList)
                    default: return .where(inner.flattenedList)
                }
            }
            var arg = ""
            var parenDepth = 1
            while let tok = c.next() {
                if tok == .lParen {
                    parenDepth += 1
                    arg.append("(")
                } else if tok == .rParen {
                    parenDepth -= 1
                    if parenDepth == 0 { break }
                    arg.append(")")
                } else {
                    arg.append(renderRawToken(tok))
                }
            }
            let full = "\(lower)(\(arg))"
            return isElement ? .pseudoElement(full) : .pseudoClass(full)
        }
        return isElement ? .pseudoElement(lower) : .pseudoClass(lower)
    }

    private static func renderRawToken(_ tok: CSSToken) -> String {
        switch tok {
            case .ident(let s): s
            case .atKeyword(let s): "@\(s)"
            case .hash(let s): "#\(s)"
            case .string(let s): "\"\(s)\""
            case .whitespace: " "
            case .colon: ":"
            case .semicolon: ";"
            case .comma: ","
            case .lBrace: "{"
            case .rBrace: "}"
            case .lParen: "("
            case .rParen: ")"
            case .lBracket: "["
            case .rBracket: "]"
            case .delim(let b): String(UnicodeScalar(b))
            case .raw(let s): s
        }
    }
}
