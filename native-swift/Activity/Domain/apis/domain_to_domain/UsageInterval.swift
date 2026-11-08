import Foundation

public enum UsageDevice: String, Codable, Hashable, Sendable {
    case mac, iphone
}

/// An app identified by bundle ID only. Window titles and URLs are never recorded.
public struct UsageApp: Codable, Hashable, Sendable {
    public var bundleID: String
    public var name: String?

    public init(bundleID: String, name: String? = nil) {
        self.bundleID = bundleID
        self.name = name
    }
}

public struct UsageInterval: Codable, Hashable, Sendable {
    public var device: UsageDevice
    public var bundleID: String
    public var appName: String?
    public var start: Date
    public var end: Date

    public init(device: UsageDevice, bundleID: String, appName: String? = nil, start: Date, end: Date) {
        self.device = device
        self.bundleID = bundleID
        self.appName = appName
        self.start = start
        self.end = end
    }

    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}
