import Metal

final class DialFramebuffer {
    let output: MTLTexture
    let multisample: MTLTexture
    let depth: MTLTexture
    init(device: MTLDevice, size: Int) throws {
        func texture(_ format: MTLPixelFormat, samples: Int) throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format,
                width: size, height: size, mipmapped: false)
            descriptor.textureType = samples == 1 ? .type2D : .type2DMultisample
            descriptor.sampleCount = samples
            descriptor.storageMode = samples == 1 ? .shared : .private
            descriptor.usage = [.renderTarget]
            guard let texture = device.makeTexture(descriptor: descriptor) else { throw DialGraphicsFailure.framebuffer }
            return texture
        }
        output = try texture(.rgba8Unorm, samples: 1)
        multisample = try texture(.rgba8Unorm, samples: 4)
        depth = try texture(.depth32Float, samples: 4)
    }
    func pass() -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = multisample
        pass.colorAttachments[0].resolveTexture = output
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        return pass
    }
}
