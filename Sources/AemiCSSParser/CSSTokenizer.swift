/// Lightweight CSS Syntax Level 3 token stream (strips comments, preserves strings/functions/parens).
public enum CSSToken: Sendable, Equatable {
    case ident(String)
    case atKeyword(String)
    case hash(String)
    case string(String)
    case whitespace
    case colon
    case semicolon
    case comma
    case lBrace
    case rBrace
    case lParen
    case rParen
    case lBracket
    case rBracket
    case delim(UInt8)
    case raw(String)
}

/// Pure-Swift UTF-8 byte tokenizer for CSS Syntax Level 3.
public enum CSSTokenizer {
    public static func tokenize(_ source: String) -> [CSSToken] {
        let bytes = Array(source.utf8)
        var tokens: [CSSToken] = []
        tokens.reserveCapacity(bytes.count / 4 + 8)
        var i = 0

        while i < bytes.count {
            let b = bytes[i]
            if isWhitespace(b) {
                while i < bytes.count, isWhitespace(bytes[i]) { i += 1 }
                tokens.append(.whitespace)
            } else if let afterComment = skipComment(bytes, at: i) {
                i = afterComment
            } else if b == 34 || b == 39 {
                let (text, next) = readString(bytes, start: i, quote: b)
                tokens.append(.string(text))
                i = next
            } else if let punct = singleByteToken(b) {
                tokens.append(punct)
                i += 1
            } else if b == 64 || b == 35 {
                let (ident, next) = readIdent(bytes, start: i + 1)
                if ident.isEmpty {
                    tokens.append(.delim(b))
                    i += 1
                } else {
                    tokens.append(b == 64 ? .atKeyword(ident.lowercased()) : .hash(ident))
                    i = next
                }
            } else if isIdentStart(bytes, at: i) {
                let (ident, next) = readIdent(bytes, start: i)
                tokens.append(.ident(ident))
                i = next
            } else {
                tokens.append(.delim(b))
                i += 1
            }
        }
        return tokens
    }

    static func skipComment(_ bytes: [UInt8], at i: Int) -> Int? {
        guard i + 1 < bytes.count, bytes[i] == 47, bytes[i + 1] == 42 else { return nil }
        var pos = i + 2
        while pos + 1 < bytes.count, !(bytes[pos] == 42 && bytes[pos + 1] == 47) { pos += 1 }
        return min(bytes.count, pos + 2)
    }

    static func isWhitespace(_ b: UInt8) -> Bool {
        b == 32 || b == 9 || b == 10 || b == 13 || b == 12
    }

    private static func singleByteToken(_ b: UInt8) -> CSSToken? {
        switch b {
            case 58: .colon
            case 59: .semicolon
            case 44: .comma
            case 123: .lBrace
            case 125: .rBrace
            case 40: .lParen
            case 41: .rParen
            case 91: .lBracket
            case 93: .rBracket
            default: nil
        }
    }

    private static func isIdentChar(_ b: UInt8) -> Bool {
        (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 45 || b == 95 || b >= 128
    }

    private static func isIdentStart(_ bytes: [UInt8], at i: Int) -> Bool {
        let b = bytes[i]
        if (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 || b >= 128 { return true }
        if b == 45, i + 1 < bytes.count {
            let n = bytes[i + 1]
            return n == 45 || (n >= 65 && n <= 90) || (n >= 97 && n <= 122) || n == 95 || n >= 128
        }
        return false
    }

    private static func readIdent(_ bytes: [UInt8], start: Int) -> (String, Int) {
        var i = start
        while i < bytes.count, isIdentChar(bytes[i]) { i += 1 }
        return (String(decoding: bytes[start ..< i], as: UTF8.self), i)
    }

    private static func readString(_ bytes: [UInt8], start: Int, quote: UInt8) -> (String, Int) {
        var out: [UInt8] = []
        var i = start + 1
        while i < bytes.count {
            let b = bytes[i]
            if b == 92, i + 1 < bytes.count {
                out.append(bytes[i + 1])
                i += 2
            } else if b == quote {
                return (String(decoding: out, as: UTF8.self), i + 1)
            } else {
                out.append(b)
                i += 1
            }
        }
        return (String(decoding: out, as: UTF8.self), i)
    }
}
