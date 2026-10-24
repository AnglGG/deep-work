import Foundation
import OpenGL.GL

enum DialGLProgram {
    static func make() throws -> GLuint {
        let program = glCreateProgram()
        for (type, source) in [(GLenum(GL_VERTEX_SHADER), DialVertex.source), (GLenum(GL_FRAGMENT_SHADER), DialFragment.source)] {
            let shader = glCreateShader(type)
            source.withCString { string in
                var pointer: UnsafePointer<GLchar>? = string
                glShaderSource(shader, 1, &pointer, nil)
            }
            glCompileShader(shader)
            var status: GLint = 0
            glGetShaderiv(shader, GLenum(GL_COMPILE_STATUS), &status)
            if status == 0 {
                var log = [GLchar](repeating: 0, count: 4096)
                glGetShaderInfoLog(shader, 4096, nil, &log)
                throw DialGraphicsFailure.shader(String(cString: log))
            }
            glAttachShader(program, shader)
            glDeleteShader(shader)
        }
        glLinkProgram(program)
        var status: GLint = 0
        glGetProgramiv(program, GLenum(GL_LINK_STATUS), &status)
        guard status != 0 else { throw DialGraphicsFailure.shader("Link failed") }
        return program
    }
}
