import Foundation
import AVFoundation
import AppKit

/// Synthesizes alarm-style alert sounds in memory (no bundled files, no network).
/// These read as *actual* alerts — square-wave beeps, a klaxon sweep, an emergency
/// two-tone — much more attention-grabbing than the gentle macOS system sounds.
enum AlertSynth {
    static let sampleRate: Double = 44_100

    /// Names that this synthesizer can produce (shown first in the picker).
    static let names = ["Alarm", "Siren", "Two-Tone", "Chime", "Pulse"]

    /// A WAV blob for a synthesized preset, or nil if the name is a system sound.
    static func wav(for name: String) -> Data? {
        let samples: [Float]
        switch name {
        case "Alarm":    samples = beeps(freq: 988, count: 3, on: 0.13, off: 0.09, wave: .square, amp: 0.85)
        case "Siren":    samples = siren(low: 600, high: 1250, dur: 1.1, amp: 0.8)
        case "Two-Tone": samples = twoTone(f1: 784, f2: 1047, seg: 0.17, cycles: 3, amp: 0.82)
        case "Chime":    samples = chime()
        case "Pulse":    samples = beeps(freq: 1175, count: 2, on: 0.10, off: 0.07, wave: .sine, amp: 0.8)
        default:         return nil
        }
        return wavData(samples)
    }

    // MARK: waveform generators

    private enum Wave { case sine, square, triangle }

    private static func tone(freq: Double, dur: Double, wave: Wave, amp: Double) -> [Float] {
        let n = Int(dur * sampleRate)
        guard n > 0 else { return [] }
        let atk = max(1, Int(0.005 * sampleRate))
        let rel = max(1, Int(0.02 * sampleRate))
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let phase = 2 * Double.pi * freq * Double(i) / sampleRate
            let s: Double
            switch wave {
            case .sine: s = sin(phase)
            case .square: s = sin(phase) >= 0 ? 1 : -1
            case .triangle: s = 2 / Double.pi * asin(sin(phase))
            }
            var env = 1.0
            if i < atk { env = Double(i) / Double(atk) }
            else if i > n - rel { env = Double(n - i) / Double(rel) }
            out[i] = Float(s * amp * env)
        }
        return out
    }

    private static func silence(_ dur: Double) -> [Float] {
        [Float](repeating: 0, count: max(0, Int(dur * sampleRate)))
    }

    private static func beeps(freq: Double, count: Int, on: Double, off: Double, wave: Wave, amp: Double) -> [Float] {
        var out: [Float] = []
        for _ in 0..<count { out += tone(freq: freq, dur: on, wave: wave, amp: amp); out += silence(off) }
        return out
    }

    private static func twoTone(f1: Double, f2: Double, seg: Double, cycles: Int, amp: Double) -> [Float] {
        var out: [Float] = []
        for _ in 0..<cycles {
            out += tone(freq: f1, dur: seg, wave: .square, amp: amp)
            out += tone(freq: f2, dur: seg, wave: .square, amp: amp)
        }
        return out
    }

    private static func siren(low: Double, high: Double, dur: Double, amp: Double) -> [Float] {
        let n = Int(dur * sampleRate)
        guard n > 0 else { return [] }
        var out = [Float](repeating: 0, count: n)
        var phase = 0.0
        for i in 0..<n {
            let x = Double(i) / Double(n)
            let f = low + (high - low) * (0.5 - 0.5 * cos(2 * Double.pi * x))  // up then back down
            phase += 2 * Double.pi * f / sampleRate
            out[i] = Float(sin(phase) * amp)
        }
        return out
    }

    private static func chime() -> [Float] {
        func bell(_ f: Double, _ dur: Double) -> [Float] {
            let n = Int(dur * sampleRate)
            var out = [Float](repeating: 0, count: n)
            let partials: [(Double, Double)] = [(1, 1), (2.0, 0.5), (2.4, 0.25)]
            for i in 0..<n {
                let t = Double(i) / sampleRate
                let env = exp(-3.2 * t / dur)
                var s = 0.0
                for (m, a) in partials { s += a * sin(2 * Double.pi * f * m * t) }
                out[i] = Float(s / 1.75 * 0.8 * env)
            }
            return out
        }
        return bell(880, 0.45) + bell(1174, 0.6)
    }

    // MARK: WAV (16-bit mono PCM)

    static func wavData(_ samples: [Float]) -> Data {
        var data = Data()
        let sr = UInt32(sampleRate)
        let channels: UInt16 = 1
        let bits: UInt16 = 16
        let byteRate = sr * UInt32(channels) * UInt32(bits / 8)
        let blockAlign = channels * (bits / 8)
        let dataSize = UInt32(samples.count * 2)

        func ascii(_ s: String) { data.append(s.data(using: .ascii)!) }
        func le32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        func le16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }

        ascii("RIFF"); le32(36 + dataSize); ascii("WAVE")
        ascii("fmt "); le32(16); le16(1); le16(channels); le32(sr); le32(byteRate); le16(blockAlign); le16(bits)
        ascii("data"); le32(dataSize)
        data.reserveCapacity(data.count + samples.count * 2)
        for f in samples {
            let v = Int16(max(-1, min(1, f)) * 32_767)
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
        }
        return data
    }
}

/// Plays alert sounds: synthesized presets via AVAudioPlayer (cached), or named
/// macOS system sounds via NSSound, falling back to the system beep.
final class SoundPlayer {
    private var players: [String: AVAudioPlayer] = [:]

    func play(named name: String) {
        DispatchQueue.main.async {
            if let player = self.synthPlayer(for: name) {
                player.currentTime = 0
                player.volume = 1.0
                player.play()
            } else if let system = NSSound(named: NSSound.Name(name)) {
                system.stop()
                system.play()
            } else {
                NSSound.beep()
            }
        }
    }

    private func synthPlayer(for name: String) -> AVAudioPlayer? {
        if let p = players[name] { return p }
        guard let data = AlertSynth.wav(for: name) else { return nil }
        let p = try? AVAudioPlayer(data: data)
        p?.prepareToPlay()
        players[name] = p
        return p
    }
}
