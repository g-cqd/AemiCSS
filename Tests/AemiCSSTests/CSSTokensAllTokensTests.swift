import AemiCSS
import Testing

@CSSTokens("card-box", "row-meta", "is-active")
private enum SampleTokens {}

@Suite("@CSSTokens allTokens Synthesis")
struct CSSTokensAllTokensTests {
    @Test("@CSSTokens synthesizes static let allTokens matching declared order")
    func allTokensSynthesized() {
        #expect(SampleTokens.allTokens == [SampleTokens.cardBox, SampleTokens.rowMeta, SampleTokens.isActive])
        #expect(SampleTokens.allTokens.map(\.name) == ["card-box", "row-meta", "is-active"])
    }
}
