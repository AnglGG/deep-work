import Metal

enum DialMetalPipeline {
    static func make(device: MTLDevice, source: String) throws -> MTLRenderPipelineState {
        let options = MTLCompileOptions()
        if #available(macOS 15, *) { options.mathMode = .safe }
        else { options.fastMathEnabled = false }
        let library = try device.makeLibrary(source: source, options: options)
        guard let vertex = library.makeFunction(name: "dialVertex"),
              let fragment = library.makeFunction(name: "dialFragment") else { throw DialGraphicsFailure.pipeline }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.rasterSampleCount = 4
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }
}
