/// Typed errors emitted by ``CSSParser`` and ``CSSSelectorParser``.
public enum CSSParseError: Error, Sendable, Equatable {
    case nestingDepthExceeded(maxDepth: Int)
    case malformedSelector(String)
    case unexpectedToken(String)
    case unterminatedBlock
}
