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
    func image(text: String, paused: Bool, running: Bool, angle: Double, held: Bool, editing: NSRange? = nil, pixelSize: Int = 600) throws -> NSImage {
        let requestedSize = min(2048, max(600, pixelSize))
        if size != requestedSize {
            framebuffer = try DialFramebuffer(device: device, size: requestedSize)
            size = requestedSize
        }
        DialScreen.pixels(text, paused: paused, running: running, editing: editing).withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, 1024, 1024), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 4096)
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
            encoder.setFragmentBytes(&parameters, length: MemoryLayout<SIMD2<Float>>.size, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: item.1)
        }
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { throw command.error ?? DialGraphicsFailure.command }
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        framebuffer.output.getBytes(&pixels, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        guard let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw DialGraphicsFailure.framebuffer }
        return NSImage(cgImage: image, size: NSSize(width: 300, height: 300))
    }
}
