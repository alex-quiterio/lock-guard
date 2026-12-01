// Makes the alert sound: two strikes of a ship's bell, then a gruff "Arrr! Scallywag aboard!".
// Run: swift Resources/make-sound.swift Resources/arrr.wav
// The bell is synthesized; the voice is macOS's built-in "Ralph", via `say`.
import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let rate = 22050.0

// A bell strike: a few inharmonic partials, each decaying at its own speed.
func bell(into samples: inout [Double], at start: Double, pitch: Double = 740) {
    let partials: [(ratio: Double, gain: Double, decay: Double)] = [(1, 1, 1.4), (2, 0.45, 0.9), (2.76, 0.35, 0.6), (5.4, 0.18, 0.3)]
    let first = Int(start * rate)
    for i in 0..<Int(2.2 * rate) where first + i < samples.count {
        let t = Double(i) / rate
        let attack = min(1, t / 0.003)
        samples[first + i] += 0.32 * attack * partials.reduce(0) { sum, p in
            sum + p.gain * exp(-t / p.decay * 3) * sin(2 * .pi * pitch * p.ratio * t)
        }
    }
}

// 16-bit mono PCM from a WAV file: the payload of its "data" chunk.
func pcm(from wav: Data) -> [Double] {
    var offset = 12
    while offset + 8 <= wav.count {
        let id = String(decoding: wav[offset..<offset + 4], as: UTF8.self)
        let size = Int(wav[offset + 4]) | Int(wav[offset + 5]) << 8 | Int(wav[offset + 6]) << 16 | Int(wav[offset + 7]) << 24
        if id == "data" {
            let body = wav[(offset + 8)..<min(wav.count, offset + 8 + size)]
            return stride(from: body.startIndex, to: body.endIndex - 1, by: 2).map {
                Double(Int16(bitPattern: UInt16(body[$0]) | UInt16(body[$0 + 1]) << 8)) / 32768
            }
        }
        offset += 8 + size + size % 2
    }
    return []
}

let voiceFile = FileManager.default.temporaryDirectory.appendingPathComponent("lock-guard-voice.wav")
let say = Process()
say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
say.arguments = ["-v", "Ralph", "-r", "150", "--file-format=WAVE", "--data-format=LEI16@22050",
                 "-o", voiceFile.path, "Arrr! Scallywag aboard!"]
try say.run()
say.waitUntilExit()
let voice = pcm(from: try Data(contentsOf: voiceFile))

let voiceStart = 0.85
var samples = Array(repeating: 0.0, count: Int((voiceStart + 0.1) * rate) + voice.count)
bell(into: &samples, at: 0)
bell(into: &samples, at: 0.32)
for (i, v) in voice.enumerated() { samples[Int(voiceStart * rate) + i] += v * 0.9 }

let peak = samples.map(abs).max() ?? 1
var data = Data()
func put32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { data.append(contentsOf: $0) } }
func put16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { data.append(contentsOf: $0) } }
data.append(contentsOf: Array("RIFF".utf8)); put32(36 + samples.count * 2)
data.append(contentsOf: Array("WAVEfmt ".utf8)); put32(16); put16(1); put16(1); put32(Int(rate)); put32(Int(rate) * 2); put16(2); put16(16)
data.append(contentsOf: Array("data".utf8)); put32(samples.count * 2)
for s in samples { put16(Int(Int16(max(-1, min(1, s / max(peak, 1) * 0.95)) * 32767)) & 0xFFFF) }
try data.write(to: out)
print("wrote \(out.path): \(String(format: "%.1f", Double(samples.count) / rate))s")
