import Foundation

@MainActor
protocol CalendarHandling: AnyObject {
    var onChange: (CalendarChangeReason) -> Void { get set }
    func handle(_ request: [String: Any], reply: @escaping ([String: Any]) -> Void)
}
