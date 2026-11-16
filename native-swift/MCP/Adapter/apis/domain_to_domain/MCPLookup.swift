import Foundation

/// A read-only question Deep Work's own assistant asks through its private server: Ángel's T3 Code threads and his
/// Notion meetings. Arguments arrive validated and bounded; the composition answers them and never writes anywhere.
public enum MCPLookup: Equatable, Sendable {
    /// Threads with activity in the last `days` days, newest first; `project` narrows by project title.
    case threads(days: Int, project: String?)
    /// Messages whose text contains `text` (case-insensitive) in the last `days` days, newest first.
    case search(text: String, days: Int)
    /// The latest `messages` messages of one thread.
    case thread(id: String, messages: Int)
    /// Meeting notes dated from `from` to `to`, both included.
    case meetings(from: MCPDate, to: MCPDate)
}

extension MCPLookup {
    /// The tool names the assistant's server exposes, in listing order.
    public static let tools = ["t3_threads", "t3_search", "t3_thread", "notion_meetings"]
}

/// What the composition answers to a lookup: a JSON object, or a short reason the source could not be read.
public enum MCPLookupAnswer: Equatable, Sendable {
    case json(Data)
    case unavailable(String)
}
