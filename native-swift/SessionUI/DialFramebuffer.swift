import Foundation
import OpenGL.GL

final class DialFramebuffer {
    var draw: GLuint = 0
    var resolved: GLuint = 0
    private var color: GLuint = 0
    private var depth: GLuint = 0
    private var output: GLuint = 0
    let size: GLsizei
    init(size: GLsizei) throws {
        self.size = size
        glGenFramebuffersEXT(1, &draw)
        glBindFramebufferEXT(GLenum(GL_FRAMEBUFFER_EXT), draw)
        glGenRenderbuffersEXT(1, &color)
        glBindRenderbufferEXT(GLenum(GL_RENDERBUFFER_EXT), color)
        glRenderbufferStorageMultisampleEXT(GLenum(GL_RENDERBUFFER_EXT), 4, GLenum(GL_RGBA8), size, size)
        glFramebufferRenderbufferEXT(GLenum(GL_FRAMEBUFFER_EXT), GLenum(GL_COLOR_ATTACHMENT0_EXT), GLenum(GL_RENDERBUFFER_EXT), color)
        glGenRenderbuffersEXT(1, &depth)
        glBindRenderbufferEXT(GLenum(GL_RENDERBUFFER_EXT), depth)
        glRenderbufferStorageMultisampleEXT(GLenum(GL_RENDERBUFFER_EXT), 4, GLenum(GL_DEPTH_COMPONENT24), size, size)
        glFramebufferRenderbufferEXT(GLenum(GL_FRAMEBUFFER_EXT), GLenum(GL_DEPTH_ATTACHMENT_EXT), GLenum(GL_RENDERBUFFER_EXT), depth)
        guard glCheckFramebufferStatusEXT(GLenum(GL_FRAMEBUFFER_EXT)) == GLenum(GL_FRAMEBUFFER_COMPLETE_EXT)
        else { throw DialGraphicsFailure.framebuffer }
        glGenFramebuffersEXT(1, &resolved)
        glBindFramebufferEXT(GLenum(GL_FRAMEBUFFER_EXT), resolved)
        glGenRenderbuffersEXT(1, &output)
        glBindRenderbufferEXT(GLenum(GL_RENDERBUFFER_EXT), output)
        glRenderbufferStorageEXT(GLenum(GL_RENDERBUFFER_EXT), GLenum(GL_RGBA8), size, size)
        glFramebufferRenderbufferEXT(GLenum(GL_FRAMEBUFFER_EXT), GLenum(GL_COLOR_ATTACHMENT0_EXT), GLenum(GL_RENDERBUFFER_EXT), output)
        guard glCheckFramebufferStatusEXT(GLenum(GL_FRAMEBUFFER_EXT)) == GLenum(GL_FRAMEBUFFER_COMPLETE_EXT)
        else { throw DialGraphicsFailure.framebuffer }
    }
    func resolve() {
        glBindFramebufferEXT(GLenum(GL_READ_FRAMEBUFFER_EXT), draw)
        glBindFramebufferEXT(GLenum(GL_DRAW_FRAMEBUFFER_EXT), resolved)
        glBlitFramebufferEXT(0, 0, size, size, 0, 0, size, size, GLbitfield(GL_COLOR_BUFFER_BIT), GLenum(GL_NEAREST))
        glBindFramebufferEXT(GLenum(GL_FRAMEBUFFER_EXT), resolved)
    }
    deinit {
        glDeleteRenderbuffersEXT(1, &color)
        glDeleteRenderbuffersEXT(1, &depth)
        glDeleteRenderbuffersEXT(1, &output)
        glDeleteFramebuffersEXT(1, &draw)
        glDeleteFramebuffersEXT(1, &resolved)
    }
}
