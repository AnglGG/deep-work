import AppKit
import Metal

enum DialGraphicsFailure: Error { case device, pipeline, framebuffer, command }

final class DialGraphics {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let depth: MTLDepthStencilState
    let buffers: [(MTLBuffer, Int)]
    let texture: MTLTexture
    var framebuffer: DialFramebuffer
    var size = 600
    /// Reused drawing buffer, created on the first frame: a rolling dial redraws at up to 60 Hz without allocating
    /// it again, and it is uploaded as drawn (the shader samples it top row first, so no flipped copy is made).
    /// The finished image still gets its own pixels each frame, because an image the layer may still be showing
    /// must never change underneath it.
    private lazy var scratch = [UInt8](repeating: 0, count: 1024 * 1024 * 4)
    init(device: MTLDevice? = MTLCreateSystemDefaultDevice(), shaderSource: String? = nil) throws {
        guard let device, device.supportsTextureSampleCount(4), let queue = device.makeCommandQueue()
        else { throw DialGraphicsFailure.device }
        self.device = device
        self.queue = queue
        pipeline = try DialMetalPipeline.make(device: device, source: shaderSource ?? DialVertex.source + DialFragment.source)
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.depthCompareFunction = .less
        descriptor.isDepthWriteEnabled = true
        guard let depth = device.makeDepthStencilState(descriptor: descriptor) else { throw DialGraphicsFailure.pipeline }
        self.depth = depth
        buffers = try DialMesh.objects().map { mesh in
            guard let buffer = mesh.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) })
            else { throw DialGraphicsFailure.framebuffer }
            return (buffer, mesh.count / 7)
        }
        let screen = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1024, height: 1024, mipmapped: false)
        screen.storageMode = .shared
        screen.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: screen) else { throw DialGraphicsFailure.framebuffer }
        self.texture = texture
        framebuffer = try DialFramebuffer(device: device, size: size)
    }
    /// One frame in flight at a time: the display texture and framebuffer are shared by every render.
    private let idle = DispatchSemaphore(value: 1)
    let pixels = DialPixelPool()
    static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    /// Checks only: off-main-thread renders fail, as with a lasting GPU failure.
    var failsInBackground = false
    /// Checks only: the next off-main-thread render fails, as with a one-off GPU failure.
    var failsOnceInBackground = false
    /// Renders and waits on the calling thread: static frames and checks. It first waits for a frame in flight, so the
    /// dial calls it only while none is (its `rendering` flag); any other caller on the main thread must do the same.
    /// `displayP3`: the image is expressed and tagged in Display P3 (a window whose backing store is Display P3), so
    /// drawing it there is a plain copy instead of a full colour conversion on the main thread every rolling frame.
    func image(text: String, paused: Bool, running: Bool, angle: Double, held: Bool, editing: NSRange? = nil, pixelSize: Int = 600, roll: DialScreen.Roll? = nil, displayP3: Bool = false) throws -> NSImage {
        idle.wait()
        defer { idle.signal() }
        let (command, output, size) = try encode(text: text, paused: paused, running: running, angle: angle, held: held, editing: editing, pixelSize: pixelSize, roll: roll, displayP3: displayP3)
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { throw command.error ?? DialGraphicsFailure.command }
        return try read(output, size: size, displayP3: displayP3)
    }
    /// Renders without waiting on the main thread (a rolling dial): the GPU wait and the readback happen on Metal's
    /// completion thread, and `completion` receives the image on the main thread, or nil if the render failed.
    func render(text: String, paused: Bool, running: Bool, angle: Double, held: Bool, pixelSize: Int, roll: DialScreen.Roll?,
                displayP3: Bool = false, completion: @escaping (NSImage?) -> Void) {
        // Called only with no frame in flight (the dial's `rendering`), so the main thread never waits here;
        // a caller breaking that contract is reported in debug builds, and still waits rather than racing.
        if idle.wait(timeout: .now()) == .timedOut { assertionFailure("DialGraphics.render with a frame in flight"); idle.wait() }
        if failsInBackground || failsOnceInBackground {
            failsOnceInBackground = false
            idle.signal(); DispatchQueue.main.async { completion(nil) }; return
        }
        let encoded: (MTLCommandBuffer, MTLTexture, Int)
        do { encoded = try encode(text: text, paused: paused, running: running, angle: angle, held: held, editing: nil, pixelSize: pixelSize, roll: roll, displayP3: displayP3) }
        catch { idle.signal(); DispatchQueue.main.async { completion(nil) }; return }
        let (command, output, size) = encoded
        command.addCompletedHandler { [self] command in
            let image = command.status == .completed ? try? read(output, size: size, displayP3: displayP3) : nil
            idle.signal()
            DispatchQueue.main.async { completion(image) }
        }
        command.commit()
    }
    private func encode(text: String, paused: Bool, running: Bool, angle: Double, held: Bool, editing: NSRange?, pixelSize: Int, roll: DialScreen.Roll?, displayP3: Bool) throws -> (MTLCommandBuffer, MTLTexture, Int) {
        let requestedSize = min(2048, max(600, pixelSize))
        if size != requestedSize {
            framebuffer = try DialFramebuffer(device: device, size: requestedSize)
            size = requestedSize
        }
        let texture = self.texture
        scratch.withUnsafeMutableBytes { bytes in
            DialScreen.draw(text, paused: paused, running: running, editing: editing, roll: roll, into: bytes)
            texture.replace(region: MTLRegionMake2D(0, 0, 1024, 1024), mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: 4096)
        }
        guard let command = queue.makeCommandBuffer(), let encoder = command.makeRenderCommandEncoder(descriptor: framebuffer.pass())
        else { throw DialGraphicsFailure.command }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setFragmentTexture(texture, index: 0)
        for (index, item) in buffers.enumerated() {
            var parameters = SIMD2<Float>(index == 1 || index == 4 ? Float(-angle * .pi / 180) : 0, held ? 1 : 0)
            encoder.setVertexBuffer(item.0, offset: 0, index: 0)
            encoder.setVertexBytes(&parameters, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
            var shading = SIMD4<Float>(parameters.x, parameters.y, displayP3 ? 1 : 0, 0)
            encoder.setFragmentBytes(&shading, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: item.1)
        }
        encoder.endEncoding()
        return (command, framebuffer.output, size)
    }
    /// The image owns pooled pixels until Core Graphics releases it, so an image the layer may still be showing
    /// never changes underneath it, and a rolling dial reuses released buffers instead of allocating one per frame.
    private func read(_ output: MTLTexture, size: Int, displayP3: Bool) throws -> NSImage {
        let bytes = size * size * 4
        let memory = pixels.take(bytes)
        output.getBytes(memory, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        let owner = Unmanaged.passRetained(DialPixelLease(pool: pixels, memory: memory, bytes: bytes)).toOpaque()
        guard let provider = CGDataProvider(dataInfo: owner, data: memory, size: bytes, releaseData: { info, _, _ in
            Unmanaged<DialPixelLease>.fromOpaque(info!).takeRetainedValue().give()
        }) else { Unmanaged<DialPixelLease>.fromOpaque(owner).takeRetainedValue().give(); throw DialGraphicsFailure.framebuffer }
        guard let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: size * 4, space: displayP3 ? Self.displayP3 : CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw DialGraphicsFailure.framebuffer }
        return NSImage(cgImage: image, size: NSSize(width: 300, height: 300))
    }
}

/// Released pixel buffers of finished dial images, kept for the next frames of the same size (a few at most).
final class DialPixelPool: @unchecked Sendable {
    private let lock = NSLock()
    private var free: [UnsafeMutableRawPointer] = []
    private var current = 0
    /// Buffers handed out and not yet released; exposed for verification.
    var leased: Int { lock.lock(); defer { lock.unlock() }; return count }
    private var count = 0
    func take(_ bytes: Int) -> UnsafeMutableRawPointer {
        lock.lock(); defer { lock.unlock() }
        count += 1
        if bytes != current { free.forEach { $0.deallocate() }; free = []; current = bytes }
        return free.popLast() ?? UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 64)
    }
    func give(_ memory: UnsafeMutableRawPointer, bytes: Int) {
        lock.lock(); defer { lock.unlock() }
        count -= 1
        // Only the current size is worth keeping; three cover the shown, the drawn and the next frame, within 16 MB
        // so a full-screen dial (16 MB a buffer at 2048 px) does not keep tens of MB idle after a roll.
        if bytes == current, free.count < Self.keptBuffers(of: bytes) { free.append(memory) } else { memory.deallocate() }
    }
    var kept: Int { lock.lock(); defer { lock.unlock() }; return free.count }
    static func keptBuffers(of bytes: Int) -> Int { max(1, min(3, (16 << 20) / max(1, bytes))) }
    deinit { free.forEach { $0.deallocate() } }
}

private final class DialPixelLease {
    let pool: DialPixelPool, memory: UnsafeMutableRawPointer, bytes: Int
    init(pool: DialPixelPool, memory: UnsafeMutableRawPointer, bytes: Int) { self.pool = pool; self.memory = memory; self.bytes = bytes }
    func give() { pool.give(memory, bytes: bytes) }
}
