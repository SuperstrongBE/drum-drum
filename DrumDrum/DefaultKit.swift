import AVFoundation

/// Kit par défaut synthétisé en mémoire au lancement : les 8 pads sont
/// jouables immédiatement, sans fichiers embarqués.
enum DefaultKit {
    static let names = ["Kick", "Snare", "Hat", "Open Hat", "Clap", "Tom bas", "Tom haut", "Cowbell"]

    static func makeBuffers(format: AVAudioFormat) -> [AVAudioPCMBuffer] {
        let sr = format.sampleRate
        let sounds: [[Float]] = [
            kick(sr),
            snare(sr),
            hat(sr, open: false),
            hat(sr, open: true),
            clap(sr),
            tom(sr, from: 95, to: 62, decay: 7),
            tom(sr, from: 180, to: 120, decay: 9),
            cowbell(sr),
        ]
        return sounds.map { buffer(from: normalize($0), format: format) }
    }

    // MARK: - Synthèse

    private static func kick(_ sr: Double) -> [Float] {
        var phase = 0.0
        return render(duration: 0.4, sr: sr) { t in
            let f = 42 + 120 * exp(-t * 28)
            phase += f / sr
            return Float(sin(2 * .pi * phase) * exp(-t * 8))
        }
    }

    private static func snare(_ sr: Double) -> [Float] {
        var noise = Noise(seed: 1)
        var phase = 0.0
        return render(duration: 0.25, sr: sr) { t in
            phase += 185 / sr
            let tone = sin(2 * .pi * phase) * exp(-t * 22) * 0.5
            let snap = Double(noise.next()) * exp(-t * 18) * 0.8
            return Float(tone + snap)
        }
    }

    private static func hat(_ sr: Double, open: Bool) -> [Float] {
        var noise = Noise(seed: 2)
        var previous = 0.0
        return render(duration: open ? 0.5 : 0.12, sr: sr) { t in
            let n = Double(noise.next())
            let highPassed = n - previous
            previous = n
            return Float(highPassed * exp(-t * (open ? 9 : 55)))
        }
    }

    private static func clap(_ sr: Double) -> [Float] {
        var noise = Noise(seed: 3)
        let bursts = [0.0, 0.012, 0.025]
        return render(duration: 0.3, sr: sr) { t in
            var env = 0.5 * exp(-t * 11)
            for b in bursts where t >= b {
                env = max(env, exp(-(t - b) * 90))
            }
            return Float(Double(noise.next()) * env)
        }
    }

    private static func tom(_ sr: Double, from: Double, to: Double, decay: Double) -> [Float] {
        var phase = 0.0
        return render(duration: 0.45, sr: sr) { t in
            let f = to + (from - to) * exp(-t * 16)
            phase += f / sr
            return Float(sin(2 * .pi * phase) * exp(-t * decay))
        }
    }

    private static func cowbell(_ sr: Double) -> [Float] {
        render(duration: 0.3, sr: sr) { t in
            let a: Double = sin(2 * .pi * 540 * t) >= 0 ? 1 : -1
            let b: Double = sin(2 * .pi * 800 * t) >= 0 ? 1 : -1
            return Float((a * 0.6 + b * 0.4) * 0.5 * exp(-t * 13))
        }
    }

    // MARK: - Utilitaires

    private static func render(duration: Double, sr: Double, _ sample: (Double) -> Float) -> [Float] {
        let count = Int(duration * sr)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            out[i] = sample(Double(i) / sr)
        }
        return out
    }

    private static func normalize(_ samples: [Float]) -> [Float] {
        let peak = samples.map(abs).max() ?? 1
        guard peak > 0 else { return samples }
        let gain = 0.89 / peak
        return samples.map { $0 * gain }
    }

    private static func buffer(from samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                      frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for channel in 0..<Int(format.channelCount) {
            buffer.floatChannelData![channel].update(from: samples, count: samples.count)
        }
        return buffer
    }

    /// Bruit blanc déterministe (xorshift64) : mêmes sons à chaque lancement.
    private struct Noise {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed &* 0x9E3779B97F4A7C15 | 1
        }

        mutating func next() -> Float {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Float(state & 0xFFFF) / 32768 - 1
        }
    }
}
