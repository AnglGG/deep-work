// swift-tools-version: 6.0
import PackageDescription

// The phone's rules, tested on the Mac without a simulator. DayDomain, CaptureDomain, RoutinesDomain, SyncDomain, SyncAdapter and TasksDomain are
// links to native-swift: the same sources the Mac app compiles, never a copy.
let shared = ["tests", "module.json"]
let package = Package(
    name: "Core", defaultLocalization: "es", platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "PhoneCore", targets: ["PhoneCore", "DayDomain"])],
    targets: [
        .target(name: "DayDomain", exclude: shared),
        .target(name: "RoutinesDomain", exclude: shared),
        .target(name: "CaptureDomain", dependencies: ["RoutinesDomain"], exclude: shared),
        .target(name: "SyncDomain", exclude: shared),
        .target(name: "SyncAdapter", dependencies: ["SyncDomain"], exclude: shared),
        .target(name: "TasksDomain", exclude: shared),
        .target(name: "PhoneCore", dependencies: ["DayDomain", "CaptureDomain", "SyncDomain", "SyncAdapter", "TasksDomain"]),
        .testTarget(name: "PhoneCoreTests", dependencies: ["PhoneCore"]),
    ],
    swiftLanguageModes: [.v5]
)
