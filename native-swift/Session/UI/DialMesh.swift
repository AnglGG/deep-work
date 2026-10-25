import Foundation

enum DialMesh {
    static func lathe(_ profile: [[Float]], fluted: Bool = false) -> [Float] {
        var vertices: [Float] = []
        let count = 1792
        for j in 0..<(profile.count - 1) {
            let a = profile[j], b = profile[j + 1]
            let dr = b[0] - a[0], dz = b[1] - a[1]
            let length = hypot(dr, dz)
            let normalR = dz / length, normalZ = -dr / length
            func vertex(_ i: Int, _ k: Int) -> [Float] {
                let q = profile[k]
                var rr = normalR, zz = normalZ
                if fluted && q[0] <= 1.444 && q[0] >= 1.32 {
                    let previous = profile[max(0, k - 1)], next = profile[min(profile.count - 1, k + 1)]
                    let ddr = next[0] - previous[0], ddz = next[1] - previous[1]
                    rr = ddz / hypot(ddr, ddz)
                    zz = -ddr / hypot(ddr, ddz)
                }
                let t = Float(i) / Float(count) * .pi * 2
                let c = cos(t), s = sin(t)
                let corr = fluted && q[0] > 1.46 && q[1] < 0.145
                let bump: Float = corr ? 0.0065 * (0.5 + 0.5 * cos(t * 112)) : 0
                let slope: Float = corr ? -0.364 * sin(t * 112) : 0
                return [(q[0] + bump) * c, (q[0] + bump) * s, q[1],
                        rr * c + s * slope * rr / max(0.01, q[0]),
                        rr * s - c * slope * rr / max(0.01, q[0]), zz, a[2]]
            }
            for i in 0..<count {
                vertices += vertex(i, j) + vertex(i + 1, j) + vertex(i, j + 1)
                vertices += vertex(i, j + 1) + vertex(i + 1, j) + vertex(i + 1, j + 1)
            }
        }
        return vertices
    }
    static func objects() -> [[Float]] {
        let body = lathe([[1.38,-0.29,0],[1.46,-0.24,0],[1.485,-0.19,0],[1.485,-0.15,0]])
        let ring = lathe([[1.46,-0.18,1],[1.49,-0.15,1],[1.49,0.09,1],[1.465,0.14,2],
            [1.444,0.16,1],[1.435,0.161,1],[1.33,0.161,2],[1.32,0.16,2],[1.287,0.139,2],[1.275,0.105,0]], fluted: true)
        let gasket = lathe([[1.28,0.10,0],[1.277,0.145,0],[1.261,0.156,0],[1.25,0.14,0]])
        let lens: [[Float]] = (0...32).map { index in
            let radius: Float = 1.252 * (1 - Float(index) / 32)
            return [radius, 0.157 + 0.041 * (1 - pow(radius / 1.252, 2)), 3]
        }
        let marker: [Float] = [-0.012,1.34,0.162,0,0,1,4, 0.012,1.34,0.162,0,0,1,4,
            -0.012,1.425,0.162,0,0,1,4, -0.012,1.425,0.162,0,0,1,4,
            0.012,1.34,0.162,0,0,1,4, 0.012,1.425,0.162,0,0,1,4]
        return [body, ring, gasket, lathe(lens), marker]
    }
}
