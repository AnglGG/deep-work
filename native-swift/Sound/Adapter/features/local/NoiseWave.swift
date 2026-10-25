import Foundation

extension NativeSoundEngine {
    static func noiseWAV(_ type: String) -> Data {
        let rate = 48_000
        let length = rate * 10
        let fade = rate / 4
        var raw = [Double](repeating: 0, count: length + fade)
        var b0 = 0.0
        var b1 = 0.0
        var b2 = 0.0
        var b3 = 0.0
        var b4 = 0.0
        var b5 = 0.0
        var b6 = 0.0
        var last = 0.0
        var rng = SystemRandomNumberGenerator()
        for i in raw.indices {
            let w = Double.random(in: -1...1, using: &rng)
            if type == "pink" {
                b0 = 0.99886 * b0 + w * 0.0555179
                b1 = 0.99332 * b1 + w * 0.0750759
                b2 = 0.969 * b2 + w * 0.153852
                b3 = 0.8665 * b3 + w * 0.3104856
                b4 = 0.55 * b4 + w * 0.5329522
                b5 = -0.7616 * b5 - w * 0.016898
                raw[i] = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
                b6 = w * 0.115926
            } else if type == "brown" {
                last = (last + 0.02 * w) / 1.02
                raw[i] = last
            } else {
                raw[i] = w
            }
        }
        for i in 0..<fade {
            let k = Double(i) / Double(fade)
            raw[i] = raw[length + i] * (1 - k) + raw[i] * k
        }
        let rms = sqrt(raw.prefix(length).reduce(0) { $0 + $1 * $1 } / Double(length))
        let scale = 0.18 / rms
        var data = Data()
        func text(_ string: String) { data.append(contentsOf: string.utf8) }
        func u16(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        func u32(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        text("RIFF")
        u32(UInt32(36 + length * 2))
        text("WAVEfmt ")
        u32(16)
        u16(1)
        u16(1)
        u32(UInt32(rate))
        u32(UInt32(rate * 2))
        u16(2)
        u16(16)
        text("data")
        u32(UInt32(length * 2))
        for sample in raw.prefix(length) {
            let pcm = Int16((min(1, max(-1, sample * scale)) * 32767).rounded())
            u16(UInt16(bitPattern: pcm))
        }
        return data
    }
}
