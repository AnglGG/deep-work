/// A title with the sheet open. The Mac may change it meanwhile: untouched here it follows, and closing the sheet writes nothing over it.
public struct TitleEdit: Equatable, Sendable {
    public var text: String
    private var base: String
    public init(_ title: String = "") { text = title; base = title }
    /// What he has written, to be saved; nil: he has not touched it.
    public var change: String? { text == base ? nil : text }
    public mutating func arrived(_ title: String) { if change == nil { self = TitleEdit(title) } }
    public mutating func saved() { base = text }
}
