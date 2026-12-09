public import AemiCSS

/// Severity level for a ``CSSDiagnostic``.
public enum CSSDiagnosticSeverity: String, Sendable, Hashable {
    case warning
    case error
}

/// A lint finding produced by ``AemiCSSLinter`` with optional Swift `#fileID`/`#line` provenance.
public struct CSSDiagnostic: Sendable, Hashable, CustomStringConvertible {
    public let severity: CSSDiagnosticSeverity
    public let ruleID: String
    public let message: String
    public let location: CSSSourceLocation?

    public init(
        severity: CSSDiagnosticSeverity,
        ruleID: String,
        message: String,
        location: CSSSourceLocation? = nil
    ) {
        self.severity = severity
        self.ruleID = ruleID
        self.message = message
        self.location = location
    }

    public var description: String {
        if let loc = location {
            return "[\(severity.rawValue)] \(loc.fileID):\(loc.line) (\(ruleID)): \(message)"
        }
        return "[\(severity.rawValue)] (\(ruleID)): \(message)"
    }
}
