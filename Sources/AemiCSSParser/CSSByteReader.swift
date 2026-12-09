/// UTF-8 byte cursor shared by `CSSParser` for balanced block/declaration scanning.
struct CSSByteReader {
    let bytes: [UInt8]
    var index: Int = 0

    var isAtEnd: Bool { index >= bytes.count }
    var peek: UInt8? { index < bytes.count ? bytes[index] : nil }

    mutating func skipSpaceAndComments() {
        while index < bytes.count {
            if CSSTokenizer.isWhitespace(bytes[index]) {
                index += 1
            } else if let next = CSSTokenizer.skipComment(bytes, at: index) {
                index = next
            } else {
                break
            }
        }
    }

    mutating func readUntil(stopBytes: [UInt8]) -> (text: String, terminator: UInt8?) {
        var out: [UInt8] = []
        var parenDepth = 0
        var bracketDepth = 0
        var quote: UInt8 = 0

        while index < bytes.count {
            let b = bytes[index]
            if quote != 0 {
                out.append(b)
                if b == 92, index + 1 < bytes.count {
                    index += 1
                    out.append(bytes[index])
                } else if b == quote {
                    quote = 0
                }
                index += 1
                continue
            }
            if let next = CSSTokenizer.skipComment(bytes, at: index) {
                index = next
                continue
            }
            if b == 34 || b == 39 {
                quote = b
                out.append(b)
                index += 1
                continue
            }
            if b == 40 {
                parenDepth += 1
            } else if b == 41 {
                parenDepth = max(0, parenDepth - 1)
            } else if b == 91 {
                bracketDepth += 1
            } else if b == 93 {
                bracketDepth = max(0, bracketDepth - 1)
            } else if parenDepth == 0, bracketDepth == 0, stopBytes.contains(b) {
                index += 1
                return (Self.trimBytes(out), b)
            }
            out.append(b)
            index += 1
        }
        return (Self.trimBytes(out), nil)
    }

    static func trimBytes(_ raw: [UInt8]) -> String {
        var lo = 0
        var hi = raw.count
        while lo < hi, CSSTokenizer.isWhitespace(raw[lo]) { lo += 1 }
        while hi > lo, CSSTokenizer.isWhitespace(raw[hi - 1]) { hi -= 1 }
        return String(decoding: raw[lo ..< hi], as: UTF8.self)
    }
}
