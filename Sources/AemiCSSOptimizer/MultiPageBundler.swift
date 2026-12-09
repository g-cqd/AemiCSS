internal import AemiCSS
internal import AemiDigest

/// Implements Pass 3 of RFC-001: optimal multi-page shared cached chunk vs per-page critical inline split.
enum MultiPageBundler {
    struct Output {
        let sharedCSS: String?
        let sharedHash: String?
        let perPageInline: [String: String]
    }

    static func bundle(
        flat: FlattenedStyleSheet,
        routes: [String],
        incidence: [[Bool]],
        classMap: [CSSClass: String],
        variableMap: [String: String],
        strategy: MultiPageBundlingStrategy
    ) -> Output {
        guard !routes.isEmpty else {
            let full = CSSSerializer.serialize(flat, classMap: classMap, variableMap: variableMap)
            return Output(
                sharedCSS: full.isEmpty ? nil : full,
                sharedHash: full.isEmpty ? nil : shortHash(full),
                perPageInline: [:]
            )
        }

        let fullSiteCSS = CSSSerializer.serialize(flat, classMap: classMap, variableMap: variableMap)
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

                let minPages = max(2, Int((Double(pageCount) / max(1.0, expectedK)).rounded(.up)))
                var isShared = Array(repeating: false, count: flat.rules.count)
                for idx in flat.rules.indices {
                    let hits = idx < incidence.count ? incidence[idx].count(where: { $0 }) : pageCount
                    let layer = flat.rules[idx].layer
                    if hits >= minPages || layer == .reset || layer == .tokens || layer == .base {
                        isShared[idx] = true
                    }
                }

                var sharedSheet = flat
                sharedSheet.rules = flat.rules.enumerated().compactMap { isShared[$0.offset] ? $0.element : nil }
                let sharedText = CSSSerializer.serialize(sharedSheet, classMap: classMap, variableMap: variableMap)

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
                        let text = CSSSerializer.serialize(pageSheet, classMap: classMap, variableMap: variableMap)
                        if !text.isEmpty { perPage[route] = text }
                    }
                }
                return Output(
                    sharedCSS: sharedText.isEmpty ? nil : sharedText,
                    sharedHash: sharedText.isEmpty ? nil : shortHash(sharedText),
                    perPageInline: perPage
                )
        }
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
            let text = CSSSerializer.serialize(pageSheet, classMap: classMap, variableMap: variableMap)
            if !text.isEmpty { perPage[route] = text }
        }
        return perPage
    }

    private static func shortHash(_ text: String) -> String {
        String(ContentDigest.sha256Hex(Array(text.utf8)).prefix(10))
    }
}
