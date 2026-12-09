/// Source code location captured from `#fileID` and `#line` for lint diagnostics.
public struct CSSSourceLocation: Sendable, Hashable {
    public let fileID: String
    public let line: Int

    public init(fileID: String = #fileID, line: Int = #line) {
        self.fileID = fileID
        self.line = line
    }
}
