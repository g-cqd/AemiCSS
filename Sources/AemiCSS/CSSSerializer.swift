internal import AemiKernel
internal import AemiKernels

/// Serializes a `StyleSheet` or `FlattenedStyleSheet` into compact or formatted CSS text backed
/// by `AemiKernel.ByteSink` (zero CoW checks), applying cascade-safe intra-rule canonicalization
/// (duplicate elimination, shorthand synthesis, value minification, and LZ77-friendly alphabetical
/// ordering) and safely neutralizing HTML `</style` breakout sequences.
public enum CSSSerializer {
    public static func serialize(
        _ sheet: StyleSheet,
        classMap: [CSSClass: String] = [:],
        variableMap: [String: String] = [:],
        pretty: Bool = false,
        canonicalize: Bool = false
    ) -> String {
        serialize(
            sheet.flattened(),
            classMap: classMap,
            variableMap: variableMap,
            pretty: pretty,
            canonicalize: canonicalize
        )
    }

    public static func serialize(
        _ flat: FlattenedStyleSheet,
        classMap: [CSSClass: String] = [:],
        variableMap: [String: String] = [:],
        pretty: Bool = false,
        canonicalize: Bool = false
    ) -> String {
        var sink = ByteSink(capacity: max(256, flat.rules.count * 48))
        var hasChunk = false
        let shouldCanonicalize = canonicalize && !pretty

        appendPrologue(
            flat,
            variableMap: variableMap,
            canonicalize: shouldCanonicalize,
            pretty: pretty,
            hasChunk: &hasChunk,
            into: &sink
        )

        let groupedByLayer = groupRules(flat.rules)
        for group in groupedByLayer {
            var bodySink = ByteSink(capacity: group.rules.count * 40)
            appendConditionGroups(
                group.rules,
                classMap: classMap,
                variableMap: variableMap,
                canonicalize: shouldCanonicalize,
                into: &bodySink
            )
            let bodyBytes = bodySink.finish()
            guard !bodyBytes.isEmpty else { continue }
            if hasChunk, pretty { sink.append(10) }
            hasChunk = true
            if let layer = group.layer {
                sink.append("@layer ")
                appendString(layer.name, into: &sink)
                sink.append(123)
                sink.append(bodyBytes)
                sink.append(125)
            } else {
                sink.append(bodyBytes)
            }
        }

        return sanitizeForStyleTag(sink.finish())
    }

    // swiftlint:disable:next function_parameter_count
    private static func appendPrologue(
        _ flat: FlattenedStyleSheet,
        variableMap: [String: String],
        canonicalize: Bool,
        pretty: Bool,
        hasChunk: inout Bool,
        into sink: inout ByteSink
    ) {
        func beginChunk(_ sink: inout ByteSink) {
            if hasChunk, pretty { sink.append(10) }
            hasChunk = true
        }

        if !flat.layerOrder.isEmpty {
            beginChunk(&sink)
            sink.append("@layer ")
            for (idx, layer) in flat.layerOrder.enumerated() {
                if idx > 0 { sink.append(44) }
                appendString(layer.name, into: &sink)
            }
            sink.append(59)
        }

        for face in flat.fontFaces {
            beginChunk(&sink)
            sink.append("@font-face{font-family:\"")
            appendString(escapeCSSString(face.family), into: &sink)
            sink.append("\";src:")
            appendString(face.src, into: &sink)
            sink.append(";font-weight:")
            appendString(face.weight.cssText, into: &sink)
            sink.append(";font-style:")
            appendString(face.style.cssText, into: &sink)
            sink.append(";font-display:")
            appendString(face.display.cssText, into: &sink)
            sink.append(125)
        }

        for page in flat.pageRules {
            beginChunk(&sink)
            if let pseudo = page.pseudo {
                sink.append("@page :")
                appendString(pseudo, into: &sink)
            } else {
                sink.append("@page")
            }
            sink.append(123)
            appendDeclarations(page.declarations, variableMap: variableMap, canonicalize: canonicalize, into: &sink)
            sink.append(125)
        }

        for kf in flat.keyframes {
            beginChunk(&sink)
            sink.append("@keyframes ")
            appendString(kf.name, into: &sink)
            sink.append(123)
            for stop in kf.stops {
                appendString(stop.label, into: &sink)
                sink.append(123)
                appendDeclarations(stop.declarations, variableMap: variableMap, canonicalize: canonicalize, into: &sink)
                sink.append(125)
            }
            sink.append(125)
        }
    }

    private struct LayerGroup {
        let layer: CSSLayer?
        var rules: [CSSFlatRule]
    }

    private static func groupRules(_ rules: [CSSFlatRule]) -> [LayerGroup] {
        var groups: [LayerGroup] = []
        for rule in rules where !rule.declarations.isEmpty {
            if let last = groups.indices.last, groups[last].layer == rule.layer {
                groups[last].rules.append(rule)
            } else {
                groups.append(LayerGroup(layer: rule.layer, rules: [rule]))
            }
        }
        return groups
    }

    private static func appendConditionGroups(
        _ rules: [CSSFlatRule],
        classMap: [CSSClass: String],
        variableMap: [String: String],
        canonicalize: Bool,
        into sink: inout ByteSink
    ) {
        var i = 0
        while i < rules.count {
            let conds = rules[i].conditions
            var j = i
            var innerSink = ByteSink(capacity: 128)
            while j < rules.count, rules[j].conditions == conds {
                let sel = rules[j].selector.render(classMap: classMap)
                if !sel.isEmpty {
                    var declSink = ByteSink(capacity: 64)
                    appendDeclarations(
                        rules[j].declarations,
                        variableMap: variableMap,
                        canonicalize: canonicalize,
                        into: &declSink
                    )
                    let declBytes = declSink.finish()
                    if !declBytes.isEmpty {
                        appendString(sel, into: &innerSink)
                        innerSink.append(123)
                        innerSink.append(declBytes)
                        innerSink.append(125)
                    }
                }
                j += 1
            }
            let innerBytes = innerSink.finish()
            if !innerBytes.isEmpty {
                for cond in conds {
                    appendString(cond.atRuleHeader, into: &sink)
                    sink.append(123)
                }
                sink.append(innerBytes)
                for _ in conds { sink.append(125) }
            }
            i = j
        }
    }

    private static func appendDeclarations(
        _ declarations: [CSSDeclaration],
        variableMap: [String: String],
        canonicalize: Bool,
        into sink: inout ByteSink
    ) {
        let list = canonicalize ? CSSDeclarationCanonicalizer.canonicalize(declarations) : declarations
        for (idx, decl) in list.enumerated() {
            if idx > 0 { sink.append(59) }  // ';'
            let prop = variableMap[decl.property] ?? decl.property
            let val = rewriteVariables(in: decl.value, map: variableMap)
            appendString(prop, into: &sink)
            sink.append(58)  // ':'
            appendString(val, into: &sink)
            if decl.isImportant { sink.append("!important") }
        }
    }

    private static func rewriteVariables(in value: String, map: [String: String]) -> String {
        guard !map.isEmpty else { return value }
        return CSSVariableName.rewriteReferences(in: value) { map[$0] }
    }

    /// Escapes a double-quoted CSS string value per CSSOM (`\`, `"`, newlines, and NUL) so dynamic
    /// inputs to `@font-face` (`family`, `url`, `format`) cannot break out of a quoted string and
    /// inject arbitrary CSS declarations or rules (CWE-116).
    public static func escapeCSSString(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.utf8.count)
        for scalar in value.unicodeScalars {
            switch scalar.value {
                case 0x00:
                    out.append("\u{FFFD}")
                case 0x22:  // "
                    out.append("\\\"")
                case 0x5C:  // \
                    out.append("\\\\")
                case 0x0A:
                    out.append("\\a ")
                case 0x0C:
                    out.append("\\c ")
                case 0x0D:
                    out.append("\\d ")
                default:
                    out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    private static func appendString(_ string: String, into sink: inout ByteSink) {
        var copy = string
        copy.withUTF8 { buf in unsafe sink.append(buf) }
    }

    /// Escapes `</style` (case-insensitive) using SIMD `AemiKernels.indexOfAny` (64 B/iter jump
    /// straight to `<`) so serialized CSS can never close an inline `<style>` tag.
    private static func sanitizeForStyleTag(_ bytes: [UInt8]) -> String {
        guard !bytes.isEmpty else { return "" }
        let firstLT: Int = bytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return bytes.count }
            return unsafe AemiKernels.firstIndexOfByte(base: base, count: bytes.count, needle: 60)
        }
        guard firstLT < bytes.count else { return String(decoding: bytes, as: UTF8.self) }

        let needle: [UInt8] = [60, 47, 115, 116, 121, 108, 101]  // "</style"
        var out = ByteSink(capacity: bytes.count + 8)
        var modified = false
        bytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            let n = bytes.count
            var i = 0
            while i < n {
                let hit = unsafe AemiKernels.firstIndexOfByte(base: base.advanced(by: i), count: n - i, needle: 60)
                if hit > 0 {
                    unsafe out.append(UnsafeBufferPointer(start: base.advanced(by: i), count: hit))
                    i += hit
                }
                guard i < n else { break }
                if i + needle.count <= n {
                    var match = true
                    for k in 0 ..< needle.count {
                        let b = bytes[i + k]
                        let lower = (b >= 65 && b <= 90) ? (b &+ 32) : b
                        if lower != needle[k] {
                            match = false
                            break
                        }
                    }
                    if match {
                        out.append("<\\/style")
                        i += needle.count
                        modified = true
                        continue
                    }
                }
                out.append(60)
                i += 1
            }
        }
        return modified ? String(decoding: out.finish(), as: UTF8.self) : String(decoding: bytes, as: UTF8.self)
    }
}
