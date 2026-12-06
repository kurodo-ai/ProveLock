import AVFoundation
import Foundation

/// Lightweight procedural mechanical padlock sound synthesizer.
/// Generates compact in-memory 16-bit PCM WAV clips played through `AVAudioPlayer`
/// with `.ambient` audio session so the hardware silent switch is strictly respected,
/// background music is never interrupted, and zero audio engine runs when idle.
@MainActor
final class LockSoundEngine {
    static let shared = LockSoundEngine()

    enum Effect: CaseIterable {
        case pinClick
        case unlockPop
        case allClearUnlock
        case lockSlam
        case rattle
        case timerStart
        case reject
        case escapeUnlock
    }

    private static let enabledKey = "lockapp.soundEffectsEnabled.v1"

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
        }
    }

    private var players: [Effect: AVAudioPlayer] = [:]
    private var sessionConfigured = false
    private var didStartWarmUp = false

    private init() {
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
    }

    /// Pre-synthesizes short interactive effects and primes AVAudioSession + AVAudioPlayer
    /// completely off the main thread so 120Hz launch/tap animations never hitch on mediaserverd IPC.
    func warmUp() {
        guard isEnabled, !didStartWarmUp else { return }
        didStartWarmUp = true
        let effectsToPrime: [Effect] = [.lockSlam, .pinClick, .rattle]
        Task.detached(priority: .userInitiated) {
            Self.configureAmbientSessionOffMain()
            let built: [(Effect, AVAudioPlayer)] = effectsToPrime.compactMap { effect in
                let data = Self.synthesizeWAVData(effect)
                guard let player = try? AVAudioPlayer(data: data) else { return nil }
                player.volume = 0.88
                player.prepareToPlay()
                return (effect, player)
            }
            await MainActor.run {
                let engine = LockSoundEngine.shared
                engine.sessionConfigured = true
                guard engine.isEnabled else { return }
                for (effect, player) in built where engine.players[effect] == nil {
                    engine.players[effect] = player
                }
            }
        }
    }

    func play(_ effect: Effect) {
        guard isEnabled else { return }
        // Fast path: already prepared off-main -> immediate playback (<0.2ms, zero frame drop)
        if let player = players[effect] {
            if player.isPlaying {
                player.stop()
            }
            player.currentTime = 0
            player.play()
            return
        }
        // Cold fallback: never block the 120Hz main thread with synchronous AVAudioSession IPC
        Task.detached(priority: .userInitiated) {
            Self.configureAmbientSessionOffMain()
            let data = Self.synthesizeWAVData(effect)
            guard let player = try? AVAudioPlayer(data: data) else { return }
            player.volume = 0.88
            player.prepareToPlay()
            await MainActor.run {
                let engine = LockSoundEngine.shared
                engine.sessionConfigured = true
                guard engine.isEnabled else { return }
                engine.players[effect] = player
                player.currentTime = 0
                player.play()
            }
        }
    }

    private nonisolated static func configureAmbientSessionOffMain() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true, options: [])
        } catch {
            // Silently skip sound playback if audio hardware is unavailable.
        }
    }

    // MARK: - Procedural Metallic Synthesis -> In-Memory 16-bit PCM WAV

    private func synthesizeWAV(_ effect: Effect) -> Data {
        Self.synthesizeWAVData(effect)
    }

    private nonisolated static func synthesizeWAVData(_ effect: Effect) -> Data {
        let sampleRate = 44_100
        let duration: Double
        switch effect {
        case .pinClick: duration = 0.055
        case .unlockPop: duration = 0.86
        case .allClearUnlock: duration = 1.24
        case .lockSlam: duration = 0.19
        case .rattle: duration = 0.16
        case .timerStart: duration = 0.12
        case .reject: duration = 0.20
        case .escapeUnlock: duration = 0.22
        }

        let frameCount = Int(Double(sampleRate) * duration)
        var pcm = Data(capacity: frameCount * 2)

        // Deterministic PRNG for clean, repeatable metallic click transients
        var seed: UInt64 = 0x5EED_CAFE_1234_5678
        func nextNoise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let val = Double((seed >> 33) & 0xFFFF_FFFF) / Double(0xFFFF_FFFF)
            return val * 2.0 - 1.0
        }

        for i in 0..<frameCount {
            let t = Double(i) / Double(sampleRate)
            let n = nextNoise()
            var sample: Double = 0

            switch effect {
            case .pinClick:
                let env = exp(-t * 140.0)
                let ping = sin(2 * .pi * 3250 * t) * 0.45 + sin(2 * .pi * 5400 * t) * 0.30
                sample = (ping + n * 0.35 * exp(-t * 260.0)) * env * 0.55

            case .unlockPop, .allClearUnlock:
                // 3-pin tumbler buildup across 0.50s anticipation ("カチッ…カチッ…カチャッ…")
                let pins: [(Double, Double, Double)] = [
                    (0.08, 2550, 0.34),
                    (0.24, 2950, 0.44),
                    (0.39, 3450, 0.56),
                ]
                for (offset, freq, gain) in pins {
                    let tp = t - offset
                    if tp >= 0 && tp < 0.055 {
                        let e = exp(-tp * 135.0)
                        let p = sin(2 * .pi * freq * tp) * 0.50
                            + sin(2 * .pi * (freq * 1.65) * tp) * 0.30
                            + n * 0.36 * exp(-tp * 250.0)
                        sample += p * e * gain
                    }
                }
                // Release at 500ms: heavy shackle spring release + brass ring ("ガチャン！！")
                let t2 = t - 0.50
                if t2 >= 0 {
                    let thudEnv = exp(-t2 * 36.0)
                    let thudFreq = 185.0 - 75.0 * min(1.0, t2 * 16.0)
                    let thud = sin(2 * .pi * thudFreq * t2) * thudEnv * 0.58

                    let clackEnv = exp(-t2 * 84.0)
                    let clack = (
                        sin(2 * .pi * 2460 * t2) * 0.42 +
                        sin(2 * .pi * 4220 * t2) * 0.28 +
                        n * 0.42 * exp(-t2 * 185.0)
                    ) * clackEnv * 0.62

                    if effect == .allClearUnlock {
                        // Deep master-vault sub-bass punch + grounded brass fifth harmonic + echo shimmer
                        let subEnv = exp(-t2 * 16.0)
                        let subFreq = 98.0 - 46.0 * min(1.0, t2 * 12.0)
                        let subPunch = sin(2 * .pi * subFreq * t2) * subEnv * 0.42

                        let ringEnv = exp(-t2 * 6.8) * min(1.0, t2 * 85.0)
                        let ring = (
                            sin(2 * .pi * 293.66 * t2) * 0.22 +
                            sin(2 * .pi * 587.33 * t2) * 0.24 +
                            sin(2 * .pi * 880.00 * t2) * 0.20 +
                            sin(2 * .pi * 1174.66 * t2) * 0.13 +
                            sin(2 * .pi * 1760.00 * t2) * 0.07
                        ) * ringEnv

                        // Secondary echo metallic shimmer at +105ms matching the echo shockwave ring
                        let te = t2 - 0.105
                        let echo = te >= 0
                            ? exp(-te * 11.0) * (sin(2 * .pi * 1760.0 * te) * 0.12 + sin(2 * .pi * 2349.32 * te) * 0.08)
                            : 0
                        sample += thud + subPunch + clack + ring + echo
                    } else {
                        let brassEnv = exp(-t2 * 15.0)
                        let brass = (
                            sin(2 * .pi * 1180 * t2) * 0.24 +
                            sin(2 * .pi * 1770 * t2) * 0.16
                        ) * brassEnv
                        sample += thud + clack + brass
                    }
                }

            case .lockSlam:
                let thudEnv = exp(-t * 34.0)
                let freq = 155.0 - 80.0 * min(1.0, t * 20.0)
                let thud = sin(2 * .pi * freq * t) * thudEnv * 0.68
                let latch = (sin(2 * .pi * 1950 * t) * 0.35 + n * 0.45 * exp(-t * 170.0)) * exp(-t * 95.0) * 0.50
                sample = thud + latch

            case .rattle:
                let hit1 = exp(-t * 115.0) * (sin(2 * .pi * 2100 * t) * 0.42 + sin(2 * .pi * 3400 * t) * 0.28 + n * 0.35 * exp(-t * 220.0))
                let t2 = t - 0.072
                let hit2 = t2 >= 0
                    ? exp(-t2 * 110.0) * (sin(2 * .pi * 1880 * t2) * 0.38 + sin(2 * .pi * 3050 * t2) * 0.24 + n * 0.30 * exp(-t2 * 210.0))
                    : 0
                sample = (hit1 + hit2 * 0.85) * 0.52

            case .timerStart:
                let e1 = exp(-t * 130.0)
                let click1 = (sin(2 * .pi * 2600 * t) * 0.40 + n * 0.30 * exp(-t * 240.0)) * e1
                let t2 = t - 0.042
                let click2 = t2 >= 0
                    ? exp(-t2 * 75.0) * (sin(2 * .pi * 1450 * t2) * 0.45 + sin(2 * .pi * 2900 * t2) * 0.25)
                    : 0
                sample = (click1 + click2) * 0.50

            case .reject:
                let e1 = exp(-t * 55.0)
                let k1 = sin(2 * .pi * 135 * t) * e1 * 0.55
                let t2 = t - 0.08
                let k2 = t2 >= 0 ? sin(2 * .pi * 112 * t2) * exp(-t2 * 48.0) * 0.50 : 0
                sample = k1 + k2

            case .escapeUnlock:
                let env = exp(-t * 28.0) * min(1.0, t * 65.0)
                let body = sin(2 * .pi * 220 * t) * 0.24 + sin(2 * .pi * 410 * t) * 0.10
                let slide = n * 0.14 * exp(-t * 45.0)
                sample = (body + slide) * env * 0.48
            }

            let clamped = max(-0.92, min(0.92, sample))
            var int16Sample = Int16(clamped * 32767.0).littleEndian
            withUnsafeBytes(of: &int16Sample) { pcm.append(contentsOf: $0) }
        }

        return wrapWAVHeader(pcmData: pcm, sampleRate: UInt32(sampleRate), channels: 1, bitsPerSample: 16)
    }

    private nonisolated static func wrapWAVHeader(pcmData: Data, sampleRate: UInt32, channels: UInt16, bitsPerSample: UInt16) -> Data {
        var header = Data(capacity: 44 + pcmData.count)
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(pcmData.count)
        let riffSize = UInt32(36) + dataSize

        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { header.append(contentsOf: $0) }
        }

        header.append(contentsOf: "RIFF".utf8)
        appendLE(riffSize)
        header.append(contentsOf: "WAVE".utf8)
        header.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // PCM
        appendLE(channels)
        appendLE(sampleRate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        header.append(contentsOf: "data".utf8)
        appendLE(dataSize)
        header.append(pcmData)
        return header
    }
}
