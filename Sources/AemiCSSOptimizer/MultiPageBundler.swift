internal import AemiCSS
internal import AemiDigest
internal import AemiKernel

/// Implements Pass 3 of RFC-001: provably cascade-safe multi-page shared cached chunk vs. per-page
/// critical inline split using Picard's (1976) exact Minimum-Weight Closure (`AemiKernel.MinimumWeightClosure`)
/// over the cross-sheet `CascadeDependencyGraph`.
///
/// Formal guarantee:
/// Because `<link rel="stylesheet" href="shared.css">` is loaded BEFORE per-page `<style>inline</style>`,
/// moving an earlier rule `i` to `inline` while placing a later conflicting rule `j` (`i < j`, same `@layer`)
/// in `shared` would reverse document order. Adding implication edges `j -> i` to `MinimumWeightClosure`
/// makes cascade inversion mathematically impossible while globally minimizing expected session transfer bytes.
enum MultiPageBundler {
    struct Output {
        let sharedCSS: String?
        let sharedHash: String?
        let perPageInline: [String: String]
    }

    // swiftlint:disable:next function_parameter_count
    static func bundle(
        flat: FlattenedStyleSheet,
        routes: [String],
        incidence: [[Bool]],
        matchWitnesses: [Set<UInt64>]? = nil,
        classMap: [CSSClass: String],
        variableMap: [String: String],
        strategy: MultiPageBundlingStrategy
    ) -> Output {
        guard !routes.isEmpty else {
            let full = CSSSerializer.serialize(
                flat,
                classMap: classMap,
                variableMap: variableMap,
                canonicalize: true
            )
            return Output(
                sharedCSS: full.isEmpty ? nil : full,
                sharedHash: full.isEmpty ? nil : shortHash(full),
                perPageInline: [:]
            )
        }

        let fullSiteCSS = CSSSerializer.serialize(
            flat,
            classMap: classMap,
            variableMap: variableMap,
            canonicalize: true
        )
        let pageCount = routes.count

        switch strategy {
            case .sharedOnly:
                return Output(
                    sharedCSS: fullSiteCSS.isEmpty ? nil : fullSiteCSS,
                    sharedHash: fullSiteCSS.isEmpty ? nil : shortHash(fullSiteCSS),
                    perPageInline: [:]
                )

            case .inlineOnly:
                return Output(
                    sharedCSS: nil,
                    sharedHash: nil,
                    perPageInline: buildInlineOnly(
                        flat: flat,
                        routes: routes,
                        incidence: incidence,
                        classMap: classMap,
                        variableMap: variableMap
                    )
                )

            case .expectedVisits(let expectedK, let inlineAllThreshold):
                if fullSiteCSS.utf8.count <= inlineAllThreshold || pageCount == 1 {
                    return Output(
                        sharedCSS: nil,
                        sharedHash: nil,
                        perPageInline: buildInlineOnly(
                            flat: flat,
                            routes: routes,
                            incidence: incidence,
                            classMap: classMap,
                            variableMap: variableMap
                        )
                    )
                }
                return bundleExpectedVisits(
                    flat: flat,
                    routes: routes,
                    incidence: incidence,
                    matchWitnesses: matchWitnesses,
                    classMap: classMap,
                    variableMap: variableMap,
                    expectedK: expectedK
                )
        }
    }

    // swiftlint:disable:next function_parameter_count
    private static func bundleExpectedVisits(
        flat: FlattenedStyleSheet,
        routes: [String],
        incidence: [[Bool]],
        matchWitnesses: [Set<UInt64>]?,
        classMap: [CSSClass: String],
        variableMap: [String: String],
        expectedK: Double
    ) -> Output {
        let pageCount = routes.count
        let clampedK = max(1.0, expectedK)
        let minPages = max(2, Int((Double(pageCount) / clampedK).rounded(.up)))
        let csdg = CascadeDependencyGraph(
            rules: flat.rules,
            matchWitnesses: matchWitnesses,
            sameLayerOnly: true
        )
        let dependencies = csdg.sharedClosureDependencies()

        let weights: [Int] = flat.rules.indices.map { idx in
            let rule = flat.rules[idx]
            if rule.layer == .reset || rule.layer == .tokens || rule.layer == .base {
                return 1_000_000
            }
            let hits = idx < incidence.count ? incidence[idx].count(where: { $0 }) : pageCount
            let ruleBytes = max(1, estimatedRuleBytes(rule, classMap: classMap, variableMap: variableMap))
            if hits >= minPages {
                return ruleBytes * (hits - minPages + 1)
            }
            return -ruleBytes * (minPages - hits)
        }

        let isShared = MinimumWeightClosure.maximumWeightClosure(
            weights: weights,
            dependencies: dependencies
        )

        var sharedSheet = flat
        sharedSheet.rules = flat.rules.enumerated().compactMap { isShared[$0.offset] ? $0.element : nil }
        let sharedText = CSSSerializer.serialize(
            sharedSheet,
            classMap: classMap,
            variableMap: variableMap,
            canonicalize: true
        )

        var perPage: [String: String] = [:]
        for (pIdx, route) in routes.enumerated() {
            let pageRules = flat.rules.enumerated()
                .compactMap { idx, rule -> CSSFlatRule? in
                    guard !isShared[idx] else { return nil }
                    let hits = idx < incidence.count ? incidence[idx][pIdx] : true
                    return hits ? rule : nil
                }
            if !pageRules.isEmpty {
                let pageSheet = FlattenedStyleSheet(layerOrder: [], rules: pageRules)
                let text = CSSSerializer.serialize(
                    pageSheet,
                    classMap: classMap,
                    variableMap: variableMap,
                    canonicalize: true
                )
                if !text.isEmpty { perPage[route] = text }
            }
        }
        return Output(
            sharedCSS: sharedText.isEmpty ? nil : sharedText,
            sharedHash: sharedText.isEmpty ? nil : shortHash(sharedText),
            perPageInline: perPage
        )
    }

    private static func estimatedRuleBytes(
        _ rule: CSSFlatRule,
        classMap: [CSSClass: String],
        variableMap: [String: String]
    ) -> Int {
        let selLen = rule.selector.render(classMap: classMap).utf8.count
        var bodyLen = 0
        for decl in rule.declarations {
            let p = variableMap[decl.property] ?? decl.property
            let v =
                variableMap.isEmpty
                ? decl.value
                : CSSVariableName.rewriteReferences(in: decl.value) { variableMap[$0] }
            bodyLen += p.utf8.count + 1 + v.utf8.count + (decl.isImportant ? 10 : 0) + 1
        }
        return selLen + 2 + bodyLen
    }

    private static func buildInlineOnly(
        flat: FlattenedStyleSheet,
        routes: [String],
        incidence: [[Bool]],
        classMap: [CSSClass: String],
        variableMap: [String: String]
    ) -> [String: String] {
        var perPage: [String: String] = [:]
        for (pIdx, route) in routes.enumerated() {
            var pageSheet = flat
            pageSheet.rules = flat.rules.enumerated()
                .compactMap { idx, rule in
                    let hits = idx < incidence.count ? incidence[idx][pIdx] : true
                    return hits ? rule : nil
                }
            let text = CSSSerializer.serialize(
                pageSheet,
                classMap: classMap,
                variableMap: variableMap,
                canonicalize: true
            )
            if !text.isEmpty { perPage[route] = text }
        }
        return perPage
    }

    private static func shortHash(_ text: String) -> String {
        String(ContentDigest.sha256Hex(Array(text.utf8)).prefix(10))
    }
}
