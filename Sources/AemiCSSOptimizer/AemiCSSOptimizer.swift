public import AemiCSS
public import AemiCSSParser
public import AemiHTML

/// Strategy controlling Pass 3 (multi-page shared chunk vs per-page critical inline CSS split).
public enum MultiPageBundlingStrategy: Sendable, Hashable {
    /// Emit all used rules inline on every page (no external stylesheet).
    case inlineOnly
    /// Emit all live site rules in a single shared cached stylesheet.
    case sharedOnly
    /// Place rule `r` in shared cached CSS iff `pageCountUsing(r) >= ceil(totalPages / expectedVisits)`,
    /// unless total site CSS is `<= inlineAllThreshold` bytes (in which case inline everything).
    case expectedVisits(Double, inlineAllThreshold: Int)
}

/// Configuration for ``AemiCSSOptimizer``.
public struct CSSOptimizationOptions: Sendable, Hashable {
    public var pruneUnusedRules: Bool
    public var pruneUnusedVariables: Bool
    public var factorDeclarations: Bool
    public var factoringByteThreshold: Int
    public var bundling: MultiPageBundlingStrategy
    public var compactClasses: Bool
    public var compactVariables: Bool
    public var preservedClasses: Set<String>
    public var preservedVariables: Set<String>

    public init(
        pruneUnusedRules: Bool = true,
        pruneUnusedVariables: Bool = true,
        factorDeclarations: Bool = true,
        factoringByteThreshold: Int = 16,
        bundling: MultiPageBundlingStrategy = .expectedVisits(2.5, inlineAllThreshold: 4096),
        compactClasses: Bool = true,
        compactVariables: Bool = false,
        preservedClasses: Set<String> = [],
        preservedVariables: Set<String> = []
    ) {
        self.pruneUnusedRules = pruneUnusedRules
        self.pruneUnusedVariables = pruneUnusedVariables
        self.factorDeclarations = factorDeclarations
        self.factoringByteThreshold = factoringByteThreshold
        self.bundling = bundling
        self.compactClasses = compactClasses
        self.compactVariables = compactVariables
        self.preservedClasses = preservedClasses
        self.preservedVariables = preservedVariables
    }
}

/// Metrics emitted alongside an ``OptimizedSiteCSS`` result.
public struct CSSOptimizationStats: Sendable, Hashable {
    public let inputRuleCount: Int
    public let liveRuleCount: Int
    public let prunedRuleCount: Int
    public let prunedVariableCount: Int
    public let factoredGroupCount: Int
    public let sharedBytes: Int
    public let totalInlineBytes: Int
}

/// Complete optimized CSS output for a multi-page static site.
public struct OptimizedSiteCSS: Sendable, Hashable {
    public let sharedCSS: String?
    public let sharedHash: String?
    public let perPageInlineCSS: [String: String]
    public let classMap: [CSSClass: String]
    public let variableMap: [String: String]
    public let stats: CSSOptimizationStats
}

/// End-to-end DOM-aware, cascade-safe CSS optimizer implementing Passes 1–4 of RFC-001.
public enum AemiCSSOptimizer {
    /// Optimizes a typed ``StyleSheet`` against pre-parsed `AemiHTML.HTMLDocument` trees.
    public static func optimize(
        _ stylesheet: StyleSheet,
        documents: [(route: String, document: HTMLDocument)],
        options: CSSOptimizationOptions = CSSOptimizationOptions()
    ) -> OptimizedSiteCSS {
        optimize(stylesheet.flattened(), documents: documents, options: options)
    }

    /// Parses raw CSS and raw HTML byte pages via `AemiCSSParser` + `AemiHTML.HTMLParser` and optimizes them.
    public static func optimize(
        _ cssSource: String,
        htmlPages: [(route: String, html: [UInt8])],
        options: CSSOptimizationOptions = CSSOptimizationOptions()
    ) throws(CSSParseError) -> OptimizedSiteCSS {
        let flat = try CSSParser.parse(cssSource)
        let docs = htmlPages.map { (route: $0.route, document: HTMLParser.parse($0.html)) }
        return optimize(flat, documents: docs, options: options)
    }

    /// Optimizes a ``FlattenedStyleSheet`` against pre-parsed `AemiHTML.HTMLDocument` trees.
    public static func optimize(
        _ input: FlattenedStyleSheet,
        documents: [(route: String, document: HTMLDocument)],
        options: CSSOptimizationOptions = CSSOptimizationOptions()
    ) -> OptimizedSiteCSS {
        let indices = documents.map { (route: $0.route, dom: DOMIndex(document: $0.document)) }
        let inputRuleCount = input.rules.count

        let pass1 = pruneRulesAndCollectWitnesses(
            input,
            indices: indices,
            prune: options.pruneUnusedRules,
            preservedClasses: options.preservedClasses
        )
        var flat = pass1.sheet
        var incidence = pass1.incidence

        let prunedVars =
            options.pruneUnusedVariables
            ? CSSPruner.pruneDeadVariables(&flat, indices: indices, preserved: options.preservedVariables) : 0
        if options.pruneUnusedRules { CSSPruner.pruneAtRules(&flat, indices: indices) }

        let classMap = CSSPruner.buildClassMap(flat: flat, indices: indices, options: options)
        let varMap =
            options.compactVariables
            ? CSSPruner.buildVariableMap(flat: flat, preserved: options.preservedVariables) : [:]

        // Re-align witnesses if pruneDeadVariables dropped empty rules.
        let alignedWitnesses: [Set<UInt64>]? =
            (prunedVars > 0) ? nil : pass1.witnesses

        let factored = DeclarationFactorer.factor(
            rules: flat.rules,
            matchWitnesses: alignedWitnesses,
            classMap: classMap,
            variableMap: varMap,
            byteThreshold: options.factoringByteThreshold,
            enablePartialFactoring: options.factorDeclarations
        )
        flat.rules = factored.rules
        if factored.factoredGroups > 0 || prunedVars > 0 {
            let preservedClasses = options.preservedClasses
            let keepAll = !options.pruneUnusedRules
            incidence = CSSPruner.recomputeIncidence(rules: flat.rules, indices: indices) { selector in
                keepAll || isSelectorAlwaysLive(selector, preservedClasses: preservedClasses)
            }
        }

        let bundled = MultiPageBundler.bundle(
            flat: flat,
            routes: indices.map(\.route),
            incidence: incidence,
            matchWitnesses: factored.witnesses,
            classMap: classMap,
            variableMap: varMap,
            strategy: options.bundling
        )

        let totalInlineBytes = bundled.perPageInline.values.reduce(0) { $0 + $1.utf8.count }
        let stats = CSSOptimizationStats(
            inputRuleCount: inputRuleCount,
            liveRuleCount: flat.rules.count,
            prunedRuleCount: max(0, inputRuleCount - pass1.sheet.rules.count),
            prunedVariableCount: prunedVars,
            factoredGroupCount: factored.factoredGroups,
            sharedBytes: bundled.sharedCSS?.utf8.count ?? 0,
            totalInlineBytes: totalInlineBytes
        )
        return OptimizedSiteCSS(
            sharedCSS: bundled.sharedCSS,
            sharedHash: bundled.sharedHash,
            perPageInlineCSS: bundled.perPageInline,
            classMap: classMap,
            variableMap: varMap,
            stats: stats
        )
    }

    private struct Pass1Result {
        let sheet: FlattenedStyleSheet
        let witnesses: [Set<UInt64>]?
        let incidence: [[Bool]]
    }

    private static func pruneRulesAndCollectWitnesses(
        _ input: FlattenedStyleSheet,
        indices: [(route: String, dom: DOMIndex)],
        prune: Bool,
        preservedClasses: Set<String>
    ) -> Pass1Result {
        guard !indices.isEmpty else {
            return Pass1Result(sheet: input, witnesses: nil, incidence: [])
        }
        var keptRules: [CSSFlatRule] = []
        var witnesses: [Set<UInt64>] = []
        var incidence: [[Bool]] = []

        for rule in input.rules {
            var matchedSelectors: [CSSSelector] = []
            var ruleWitness: Set<UInt64> = []
            var pageHits = Array(repeating: false, count: indices.count)
            var ruleHasAlwaysLive = rule.preserved

            for single in rule.selector.flattenedList {
                let alwaysLive = rule.preserved || isSelectorAlwaysLive(single, preservedClasses: preservedClasses)
                if alwaysLive { ruleHasAlwaysLive = true }
                var selectorMatched = alwaysLive
                for (pIdx, entry) in indices.enumerated() {
                    let hits = entry.dom.matchedElements(for: single)
                    if !hits.isEmpty {
                        selectorMatched = true
                        pageHits[pIdx] = true
                        let pagePrefix = UInt64(pIdx) << 32
                        for elemIdx in hits { ruleWitness.insert(pagePrefix | UInt64(elemIdx)) }
                    }
                }
                if selectorMatched || !prune { matchedSelectors.append(single) }
            }

            if !matchedSelectors.isEmpty {
                let sel: CSSSelector = matchedSelectors.count == 1 ? matchedSelectors[0] : .list(matchedSelectors)
                keptRules.append(
                    CSSFlatRule(
                        layer: rule.layer,
                        conditions: rule.conditions,
                        selector: sel,
                        declarations: rule.declarations,
                        preserved: rule.preserved || ruleHasAlwaysLive
                    )
                )
                witnesses.append(ruleWitness)
                if !prune || ruleHasAlwaysLive {
                    pageHits = Array(repeating: true, count: indices.count)
                }
                incidence.append(pageHits)
            }
        }

        var next = input
        next.rules = keptRules
        return Pass1Result(sheet: next, witnesses: witnesses, incidence: incidence)
    }

    private static func isSelectorAlwaysLive(_ selector: CSSSelector, preservedClasses: Set<String>) -> Bool {
        if isAlwaysLive(selector) { return true }
        guard !preservedClasses.isEmpty else { return false }
        var referenced: Set<CSSClass> = []
        selector.referencedClasses(into: &referenced)
        return referenced.contains { preservedClasses.contains($0.name) }
    }

    private static func isAlwaysLive(_ selector: CSSSelector) -> Bool {
        switch selector {
            case .root, .universal: return true
            case .element(let tag): return tag == "html" || tag == "body"
            default: return false
        }
    }
}
