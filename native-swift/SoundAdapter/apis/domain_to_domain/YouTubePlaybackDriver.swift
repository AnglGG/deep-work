import Foundation

@MainActor public protocol YouTubePlaybackDriver: AnyObject {
    var snapshot: AdapterPlayback { get }
    var onChange: (() -> Void)? { get set }
    func connect(_ url: String) throws
    func cancelConnection()
    func play() throws
    func pause()
    func volume(_ value: Double) throws
    func seek(_ time: Double) throws
    func select(id: String, index: Int) throws
}

public extension YouTubePlaybackDriver { func cancelConnection() {} }
