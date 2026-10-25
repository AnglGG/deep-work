import AppKit

// Measures differences without inventing or widening a visual acceptance threshold.
func visualComparison(_ native: URL, reference: URL, output: URL) throws {
    let actual = NSBitmapImageRep(data: try Data(contentsOf: native))!
    let expected = NSBitmapImageRep(data: try Data(contentsOf: reference))!
    guard actual.pixelsWide == expected.pixelsWide, actual.pixelsHigh == expected.pixelsHigh
    else { throw NSError(domain: "Snapshot dimensions differ", code: 1) }
    var sum = 0.0, squared = 0.0, maximum = 0.0
    var count = 0
    for y in stride(from: 0, to: actual.pixelsHigh, by: 4) {
        for x in stride(from: 0, to: actual.pixelsWide, by: 4) {
            let lhs = actual.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
            let rhs = expected.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
            for delta in [abs(lhs.redComponent - rhs.redComponent), abs(lhs.greenComponent - rhs.greenComponent),
                          abs(lhs.blueComponent - rhs.blueComponent)] {
                sum += delta
                squared += delta * delta
                maximum = max(maximum, delta)
                count += 1
            }
        }
    }
    let report: [String: Any] = ["reference": reference.lastPathComponent, "native": native.lastPathComponent,
        "width": actual.pixelsWide, "height": actual.pixelsHigh, "sampleStride": 4,
        "meanAbsoluteChannelDifference": sum / Double(count), "rootMeanSquareChannelDifference": sqrt(squared / Double(count)),
        "maxChannelDifference": maximum, "automaticVisualParityClaim": false]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output)
}
