import Foundation

@MainActor
protocol CalendarHandling: AnyObject {
    func handle(_ request: [String: Any], reply: @escaping ([String: Any]) -> Void)
}
