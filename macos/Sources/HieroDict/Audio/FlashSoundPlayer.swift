import AppKit
import Foundation

enum FlashSoundEvent: Hashable {
    case correct
    case wrong
    case combo
    case dailyGoal
    case sessionComplete(highAccuracy: Bool)
}

@MainActor
final class FlashSoundPlayer {
    static let shared = FlashSoundPlayer()

    nonisolated static let enabledKey = "flashSoundsEnabled"
    nonisolated static let volumeKey = "flashSoundVolume"
    nonisolated static let styleKey = "flashSoundStyle"

    private struct CacheKey: Hashable {
        let style: FlashSoundStyle
        let event: FlashSoundEvent
    }

    private struct ToneNote {
        let midi: Double
        let start: Double
        let duration: Double
        let gain: Double
    }

    private var wavCache: [CacheKey: Data] = [:]
    private var activeSounds: [NSSound] = []

    private init() {}

    var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    var volume: Double {
        if UserDefaults.standard.object(forKey: Self.volumeKey) == nil {
            return 0.65
        }
        return min(1.0, max(0.05, UserDefaults.standard.double(forKey: Self.volumeKey)))
    }

    var style: FlashSoundStyle {
        let raw = UserDefaults.standard.string(forKey: Self.styleKey) ?? FlashSoundStyle.warm.rawValue
        return FlashSoundStyle(rawValue: raw) ?? .warm
    }

    func playForAttempt(isCorrect: Bool, outcome: FlashAttemptOutcome) {
        if outcome.justCompletedDailyGoal {
            play(.dailyGoal)
            return
        }
        if isCorrect {
            let streak = outcome.summary.currentAnswerStreak
            if streak == 3 || streak == 5 || (streak >= 10 && streak % 5 == 0) {
                play(.combo)
            } else {
                play(.correct)
            }
        } else {
            play(.wrong)
        }
    }

    func play(
        _ event: FlashSoundEvent,
        ignoreEnabledFlag: Bool = false,
        styleOverride: FlashSoundStyle? = nil,
        volumeOverride: Double? = nil
    ) {
        guard ignoreEnabledFlag || isEnabled else { return }
        let resolvedStyle = styleOverride ?? style
        let resolvedVolume = min(1.0, max(0.05, volumeOverride ?? volume))
        let key = CacheKey(style: resolvedStyle, event: event)

        let wavData: Data
        if let cached = wavCache[key] {
            wavData = cached
        } else {
            wavData = Self.synthesizeWAV(event: event, style: resolvedStyle)
            wavCache[key] = wavData
        }

        activeSounds.removeAll { !$0.isPlaying }
        if activeSounds.count >= 6 {
            let oldest = activeSounds.removeFirst()
            oldest.stop()
        }

        guard let sound = NSSound(data: wavData) else { return }
        sound.volume = Float(resolvedVolume)
        activeSounds.append(sound)
        sound.play()
    }

    private static func midiToHz(_ midi: Double) -> Double {
        440.0 * pow(2.0, (midi - 69.0) / 12.0)
    }

    private static func notes(for event: FlashSoundEvent, style: FlashSoundStyle) -> [ToneNote] {
        switch style {
        case .warm:
            switch event {
            case .correct:
                return [
                    ToneNote(midi: 72, start: 0.00, duration: 0.14, gain: 0.54),
                    ToneNote(midi: 79, start: 0.075, duration: 0.24, gain: 0.62)
                ]
            case .wrong:
                return [
                    ToneNote(midi: 64, start: 0.00, duration: 0.13, gain: 0.42),
                    ToneNote(midi: 60, start: 0.095, duration: 0.22, gain: 0.36)
                ]
            case .combo:
                return [
                    ToneNote(midi: 72, start: 0.00, duration: 0.14, gain: 0.48),
                    ToneNote(midi: 76, start: 0.065, duration: 0.16, gain: 0.54),
                    ToneNote(midi: 79, start: 0.13, duration: 0.28, gain: 0.64)
                ]
            case .dailyGoal:
                return [
                    ToneNote(midi: 72, start: 0.00, duration: 0.18, gain: 0.46),
                    ToneNote(midi: 76, start: 0.085, duration: 0.20, gain: 0.52),
                    ToneNote(midi: 79, start: 0.17, duration: 0.24, gain: 0.56),
                    ToneNote(midi: 84, start: 0.255, duration: 0.46, gain: 0.66),
                    ToneNote(midi: 79, start: 0.255, duration: 0.40, gain: 0.26)
                ]
            case .sessionComplete(let highAccuracy):
                if highAccuracy {
                    return [
                        ToneNote(midi: 77, start: 0.00, duration: 0.16, gain: 0.44),
                        ToneNote(midi: 79, start: 0.08, duration: 0.16, gain: 0.48),
                        ToneNote(midi: 81, start: 0.16, duration: 0.18, gain: 0.52),
                        ToneNote(midi: 84, start: 0.25, duration: 0.46, gain: 0.64),
                        ToneNote(midi: 77, start: 0.25, duration: 0.40, gain: 0.22)
                    ]
                } else {
                    return [
                        ToneNote(midi: 72, start: 0.00, duration: 0.16, gain: 0.42),
                        ToneNote(midi: 74, start: 0.09, duration: 0.18, gain: 0.46),
                        ToneNote(midi: 79, start: 0.19, duration: 0.36, gain: 0.54)
                    ]
                }
            }

        case .bright:
            switch event {
            case .correct:
                return [
                    ToneNote(midi: 74, start: 0.00, duration: 0.13, gain: 0.54),
                    ToneNote(midi: 81, start: 0.065, duration: 0.25, gain: 0.66)
                ]
            case .wrong:
                return [
                    ToneNote(midi: 63, start: 0.00, duration: 0.12, gain: 0.42),
                    ToneNote(midi: 59, start: 0.085, duration: 0.22, gain: 0.38)
                ]
            case .combo:
                return [
                    ToneNote(midi: 74, start: 0.00, duration: 0.13, gain: 0.48),
                    ToneNote(midi: 78, start: 0.055, duration: 0.16, gain: 0.56),
                    ToneNote(midi: 81, start: 0.115, duration: 0.28, gain: 0.66)
                ]
            case .dailyGoal:
                return [
                    ToneNote(midi: 74, start: 0.00, duration: 0.16, gain: 0.48),
                    ToneNote(midi: 78, start: 0.075, duration: 0.18, gain: 0.54),
                    ToneNote(midi: 81, start: 0.15, duration: 0.22, gain: 0.58),
                    ToneNote(midi: 86, start: 0.23, duration: 0.48, gain: 0.68),
                    ToneNote(midi: 81, start: 0.23, duration: 0.42, gain: 0.28)
                ]
            case .sessionComplete(let highAccuracy):
                if highAccuracy {
                    return [
                        ToneNote(midi: 74, start: 0.00, duration: 0.14, gain: 0.46),
                        ToneNote(midi: 78, start: 0.07, duration: 0.15, gain: 0.50),
                        ToneNote(midi: 81, start: 0.14, duration: 0.18, gain: 0.56),
                        ToneNote(midi: 86, start: 0.22, duration: 0.48, gain: 0.66),
                        ToneNote(midi: 78, start: 0.22, duration: 0.42, gain: 0.24)
                    ]
                } else {
                    return [
                        ToneNote(midi: 74, start: 0.00, duration: 0.14, gain: 0.44),
                        ToneNote(midi: 76, start: 0.08, duration: 0.16, gain: 0.48),
                        ToneNote(midi: 81, start: 0.17, duration: 0.34, gain: 0.56)
                    ]
                }
            }

        case .minimal:
            switch event {
            case .correct:
                return [
                    ToneNote(midi: 79, start: 0.00, duration: 0.13, gain: 0.42)
                ]
            case .wrong:
                return [
                    ToneNote(midi: 62, start: 0.00, duration: 0.14, gain: 0.34)
                ]
            case .combo:
                return [
                    ToneNote(midi: 79, start: 0.00, duration: 0.11, gain: 0.40),
                    ToneNote(midi: 83, start: 0.065, duration: 0.18, gain: 0.46)
                ]
            case .dailyGoal:
                return [
                    ToneNote(midi: 79, start: 0.00, duration: 0.14, gain: 0.40),
                    ToneNote(midi: 83, start: 0.08, duration: 0.16, gain: 0.44),
                    ToneNote(midi: 86, start: 0.16, duration: 0.28, gain: 0.50)
                ]
            case .sessionComplete:
                return [
                    ToneNote(midi: 72, start: 0.00, duration: 0.14, gain: 0.38),
                    ToneNote(midi: 79, start: 0.09, duration: 0.28, gain: 0.46)
                ]
            }
        }
    }

    private static func synthesizeWAV(event: FlashSoundEvent, style: FlashSoundStyle) -> Data {
        let sampleRate = 44_100
        let sampleRateDouble = Double(sampleRate)
        let recipe = notes(for: event, style: style)
        let totalDuration = (recipe.map { $0.start + $0.duration }.max() ?? 0.25) + 0.04
        let frameCount = max(1, Int(ceil(totalDuration * sampleRateDouble)))

        var mix = [Double](repeating: 0.0, count: frameCount)
        let isWrong = (event == .wrong)

        for note in recipe {
            let freq = midiToHz(note.midi)
            let startIdx = max(0, Int(note.start * sampleRateDouble))
            let noteFrames = max(1, Int(note.duration * sampleRateDouble))
            let endIdx = min(frameCount, startIdx + noteFrames)
            let attackTime = style == .bright ? 0.003 : 0.005
            let decayTau = note.duration * (style == .minimal ? 0.34 : 0.40)

            for idx in startIdx..<endIdx {
                let t = Double(idx - startIdx) / sampleRateDouble
                let remaining = note.duration - t

                let attackEnv: Double = t < attackTime
                    ? 0.5 * (1.0 - cos(.pi * (t / attackTime)))
                    : 1.0
                let releaseEnv: Double = remaining < 0.012
                    ? max(0.0, remaining / 0.012)
                    : 1.0
                let decayEnv = exp(-t / max(0.02, decayTau))
                let env = attackEnv * releaseEnv * decayEnv

                let phase = 2.0 * .pi * freq * t
                let sample: Double
                switch style {
                case .warm:
                    if isWrong {
                        sample = sin(phase) + 0.14 * sin(2.0 * phase) * exp(-t * 18.0)
                    } else {
                        sample = sin(phase)
                            + 0.26 * sin(2.0 * phase) * exp(-t * 12.0)
                            + 0.10 * sin(3.0 * phase) * exp(-t * 26.0)
                    }
                case .bright:
                    if isWrong {
                        sample = sin(phase) + 0.18 * sin(2.0 * phase) * exp(-t * 14.0)
                    } else {
                        sample = sin(phase)
                            + 0.34 * sin(2.0 * phase) * exp(-t * 8.0)
                            + 0.18 * sin(3.0 * phase) * exp(-t * 16.0)
                            + 0.08 * sin(4.0 * phase) * exp(-t * 24.0)
                    }
                case .minimal:
                    sample = sin(phase) + 0.08 * sin(2.0 * phase) * exp(-t * 20.0)
                }

                mix[idx] += sample * note.gain * env * 0.55
            }
        }

        let dataSize = frameCount * 2
        var wav = Data(capacity: 44 + dataSize)

        func appendASCII(_ text: String) {
            wav.append(contentsOf: text.utf8)
        }
        func appendUInt32LE(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { wav.append(contentsOf: $0) }
        }
        func appendUInt16LE(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { wav.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendUInt32LE(UInt32(36 + dataSize))
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendUInt32LE(16)
        appendUInt16LE(1)
        appendUInt16LE(1)
        appendUInt32LE(UInt32(sampleRate))
        appendUInt32LE(UInt32(sampleRate * 2))
        appendUInt16LE(2)
        appendUInt16LE(16)
        appendASCII("data")
        appendUInt32LE(UInt32(dataSize))

        for raw in mix {
            let shaped = tanh(raw)
            let clamped = max(-1.0, min(1.0, shaped))
            var pcm = Int16(clamped * 32_767.0).littleEndian
            withUnsafeBytes(of: &pcm) { wav.append(contentsOf: $0) }
        }

        return wav
    }
}
