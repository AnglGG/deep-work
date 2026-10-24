import AppKit
import OpenGL.GL

enum DialGraphicsFailure: Error { case context, shader(String), framebuffer }

final class DialGraphics {
    let context: NSOpenGLContext
    let program: GLuint
    var buffers: [(GLuint, Int)] = []
    var texture: GLuint = 0
    let framebuffer: DialFramebuffer
    let size: GLsizei = 600
    init() throws {
        let attributes: [NSOpenGLPixelFormatAttribute] = [UInt32(NSOpenGLPFAAccelerated),
            UInt32(NSOpenGLPFAColorSize), 32, UInt32(NSOpenGLPFADepthSize), 24, 0]
        guard let format = NSOpenGLPixelFormat(attributes: attributes),
              let context = NSOpenGLContext(format: format, share: nil) else { throw DialGraphicsFailure.context }
        self.context = context
        context.makeCurrentContext()
        program = try DialGLProgram.make()
        glUseProgram(program)
        for mesh in DialMesh.objects() {
            var buffer: GLuint = 0
            glGenBuffers(1, &buffer)
            glBindBuffer(GLenum(GL_ARRAY_BUFFER), buffer)
            mesh.withUnsafeBytes { glBufferData(GLenum(GL_ARRAY_BUFFER), $0.count, $0.baseAddress, GLenum(GL_STATIC_DRAW)) }
            buffers.append((buffer, mesh.count / 7))
        }
        glGenTextures(1, &texture)
        glBindTexture(GLenum(GL_TEXTURE_2D), texture)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MIN_FILTER), GL_LINEAR)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MAG_FILTER), GL_LINEAR)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_S), GL_CLAMP_TO_EDGE)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_T), GL_CLAMP_TO_EDGE)
        framebuffer = try DialFramebuffer(size: size)
    }
    func image(text: String, paused: Bool, running: Bool, angle: Double, held: Bool, editing: NSRange? = nil) -> NSImage {
        context.makeCurrentContext()
        glUseProgram(program)
        glBindFramebufferEXT(GLenum(GL_FRAMEBUFFER_EXT), framebuffer.draw)
        glViewport(0, 0, size, size)
        glBindTexture(GLenum(GL_TEXTURE_2D), texture)
        DialScreen.pixels(text, paused: paused, running: running, editing: editing).withUnsafeBytes {
            glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA, 1024, 1024, 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), $0.baseAddress)
        }
        glClearColor(0, 0, 0, 0)
        glClear(GLbitfield(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT))
        glEnable(GLenum(GL_DEPTH_TEST))
        glUniform1f(glGetUniformLocation(program, "grip"), held ? 1 : 0)
        for (index, item) in buffers.enumerated() {
            glBindBuffer(GLenum(GL_ARRAY_BUFFER), item.0)
            for (name, count, offset) in [("p", 3, 0), ("n", 3, 12), ("m", 1, 24)] {
                let location = GLuint(glGetAttribLocation(program, name))
                glEnableVertexAttribArray(location)
                glVertexAttribPointer(location, GLint(count), GLenum(GL_FLOAT), GLboolean(GL_FALSE), 28, UnsafeRawPointer(bitPattern: offset))
            }
            glUniform1f(glGetUniformLocation(program, "turn"), index == 1 || index == 4 ? Float(-angle * .pi / 180) : 0)
            glDrawArrays(GLenum(GL_TRIANGLES), 0, GLsizei(item.1))
        }
        framebuffer.resolve()
        var pixels = [UInt8](repeating: 0, count: Int(size * size * 4))
        glReadPixels(0, 0, size, size, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), &pixels)
        let row = Int(size * 4)
        let flipped = (0..<Int(size)).reversed().flatMap { Array(pixels[($0 * row)..<(($0 + 1) * row)]) }
        let provider = CGDataProvider(data: Data(flipped) as CFData)!
        let image = CGImage(width: Int(size), height: Int(size), bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return NSImage(cgImage: image, size: NSSize(width: 300, height: 300))
    }
    deinit {
        context.makeCurrentContext()
        for var item in buffers { glDeleteBuffers(1, &item.0) }
        glDeleteTextures(1, &texture)
        glDeleteProgram(program)
    }
}
