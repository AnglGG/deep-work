import AppKit
@testable import SessionUI

func metalChecks(_ checks: Checks) throws {
    do {
        _ = try DialGraphics(device:nil)
        try checks.expect("Unavailable Metal device surfaces error", false)
    } catch DialGraphicsFailure.device {
        try checks.expect("Unavailable Metal device surfaces error", true)
    }
    do {
        _ = try DialGraphics(shaderSource:"invalid shader")
        try checks.expect("Invalid Metal pipeline surfaces error", false)
    } catch {
        try checks.expect("Invalid Metal pipeline surfaces error", true)
    }
    let graphics = try DialGraphics()
    try checks.expect("Metal retains four samples", graphics.framebuffer.multisample.sampleCount == 4 && graphics.framebuffer.depth.sampleCount == 4)
    let image = try graphics.image(text:"37:00", paused:false, running:false, angle:74, held:false)
    try checks.expect("Metal produces original dial geometry", image.size == NSSize(width:300, height:300) && graphics.buffers.count == 5)
}
