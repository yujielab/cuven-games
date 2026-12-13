import AVFoundation

// 音效（网页端 sound）：网页端不用音频文件，全靠 Web Audio 现合成（振荡器 + 滤波噪声 + 包络 + 一点混响）。
// 这里照同样的配方离线合成成一段 PCM 再放：每个声音的频率、时长、音量、滤波、包络都和网页端一样，听起来是同一套声音。
// 静音开关打开时不响（.ambient），也不打断别的 App 在放的音乐

@MainActor
final class SoundFX {
    static let shared = SoundFX()

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    /// 混响前面的总线：八路送混响的声音先在这里汇合（混响只有一个输入）
    private let wetBus = AVAudioMixerNode()
    private var dry: [AVAudioPlayerNode] = []
    private var wet: [AVAudioPlayerNode] = []
    private var slot = 0
    private var ready = false
    private let format = AVAudioFormat(standardFormatWithSampleRate: Synth.rate, channels: 1)!

    /// 打击类的声音每次音高、音量差一点点，连着响也不像机关枪；和弦、旋律不动
    private static let human: Set<String> = ["tap", "card", "coin", "tick", "spend", "swoosh", "pop", "reel", "chips", "reelStop", "slap"]
    private static let gainOnly: Set<String> = ["clink"]
    /// 混响送量：和弦、号角带一点空间感，打击声保持干脆
    private static let wetOf: [String: Double] = ["set": 0.3, "victory": 0.4, "win": 0.35, "jackpot": 0.25, "achieve": 0.3, "double": 0.2, "combo": 0.2,
                                                  "turn": 0.15, "sparkle": 0.3, "coin": 0.1, "clink": 0.1, "stamp": 0.12, "defeat": 0.3, "cash": 0.15, "pluck": 0.2]

    private func ensure() -> Bool {
        if ready { return engine.isRunning || (try? engine.start()) != nil }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}
        reverb.loadFactoryPreset(.mediumHall)
        reverb.wetDryMix = 100
        engine.attach(reverb)
        engine.attach(wetBus)
        let stereo = engine.mainMixerNode.outputFormat(forBus: 0)
        let busFormat = AVAudioFormat(standardFormatWithSampleRate: stereo.sampleRate > 0 ? stereo.sampleRate : Synth.rate, channels: 2)
        engine.connect(wetBus, to: reverb, format: busFormat)
        engine.connect(reverb, to: engine.mainMixerNode, format: busFormat)
        wetBus.outputVolume = 0.6
        for _ in 0..<8 {
            let d = AVAudioPlayerNode(), w = AVAudioPlayerNode()
            engine.attach(d)
            engine.attach(w)
            engine.connect(d, to: engine.mainMixerNode, format: format)
            engine.connect(w, to: wetBus, format: format)
            dry.append(d)
            wet.append(w)
        }
        ready = true
        engine.prepare()
        do { try engine.start() } catch { return false }
        dry.forEach { $0.play() }
        wet.forEach { $0.play() }
        return true
    }

    /// 放一个声音：delay 秒以后，arg 是有的声音要的参数（翻倍几次、第几枚金币、音高……）
    func play(_ name: String, delay: Double = 0, arg: Double? = nil) {
        guard Profile.sound, ensure() else { return }
        var jit: Synth.Jitter? = nil
        if Self.human.contains(name) { jit = Synth.Jitter(cents: Double.random(in: -35...35), gain: Double.random(in: 0.88...1.12)) }
        else if Self.gainOnly.contains(name) { jit = Synth.Jitter(cents: 0, gain: Double.random(in: 0.85...1.15)) }
        guard let samples = Synth.render(name, arg: arg, jitter: jit), !samples.isEmpty else { return }
        let n = AVAudioFrameCount(samples.count)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n) else { return }
        buf.frameLength = n
        samples.withUnsafeBufferPointer { src in buf.floatChannelData![0].update(from: src.baseAddress!, count: samples.count) }
        let i = slot % dry.count
        slot += 1
        let when = delay > 0 ? AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: delay)) : nil
        dry[i].scheduleBuffer(buf, at: when, options: [], completionHandler: nil)
        if let w = Self.wetOf[name], w > 0, let wb = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n) {
            wb.frameLength = n
            for k in 0..<samples.count { wb.floatChannelData![0][k] = samples[k] * Float(w) }
            wet[i].scheduleBuffer(wb, at: when, options: [], completionHandler: nil)
        }
    }
}

/// 离线合成：和网页端 Web Audio 的节点一样的算法（振荡器、双二阶滤波、指数包络）
enum Synth {
    static let rate = 44100.0
    static let master: Float = 0.22

    struct Jitter { var cents: Double; var gain: Double }

    /// 一个声音的混音台：各个音往里加
    final class Mix {
        var out: [Float] = []
        let jit: Jitter?
        init(_ jit: Jitter?) { self.jit = jit }

        func ensure(_ n: Int) { if out.count < n { out.append(contentsOf: repeatElement(0, count: n - out.count)) } }
        func idx(_ t: Double) -> Int { max(0, Int((t * rate).rounded())) }
    }

    enum Wave { case sine, triangle, square, sawtooth }
    enum Filter { case lowpass, highpass, bandpass }

    /// Web Audio 的指数包络：一串 (时刻, 值)，相邻两点之间按指数插值，第一个点之前用第一个值、最后一个点之后保持
    struct Env {
        var pts: [(Double, Double)]
        func at(_ t: Double) -> Double {
            guard let f = pts.first else { return 0 }
            if t <= f.0 { return f.1 }
            for k in 1..<pts.count {
                let (t0, v0) = pts[k - 1], (t1, v1) = pts[k]
                if t <= t1 { return t1 > t0 ? v0 * pow(v1 / v0, (t - t0) / (t1 - t0)) : v1 }
            }
            return pts[pts.count - 1].1
        }
    }

    /// RBJ 双二阶滤波（Web Audio 的 lowpass / highpass 的 Q 按分贝算，bandpass 的 Q 就是 Q）
    struct Biquad {
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

        mutating func set(_ type: Filter, f: Double, q: Double) {
            let w0 = 2 * Double.pi * min(f, rate * 0.49) / rate
            let c = cos(w0), s = sin(w0)
            let qq = type == .bandpass ? max(q, 1e-4) : pow(10, q / 20)
            let alpha = s / (2 * qq)
            var B0 = 0.0, B1 = 0.0, B2 = 0.0
            switch type {
            case .lowpass: B0 = (1 - c) / 2; B1 = 1 - c; B2 = (1 - c) / 2
            case .highpass: B0 = (1 + c) / 2; B1 = -(1 + c); B2 = (1 + c) / 2
            case .bandpass: B0 = alpha; B1 = 0; B2 = -alpha
            }
            let a0 = 1 + alpha
            b0 = B0 / a0; b1 = B1 / a0; b2 = B2 / a0; a1 = -2 * c / a0; a2 = (1 - alpha) / a0
        }

        mutating func run(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    static func osc(_ w: Wave, _ ph: Double, _ dt: Double) -> Double {
        switch w {
        case .sine: return sin(2 * Double.pi * ph)
        case .triangle: return 1 - 4 * abs(ph - 0.5)
        case .sawtooth: return 2 * ph - 1 - blep(ph, dt)
        case .square:
            var v = ph < 0.5 ? 1.0 : -1.0
            v += blep(ph, dt)
            v -= blep((ph + 0.5).truncatingRemainder(dividingBy: 1), dt)
            return v
        }
    }

    /// PolyBLEP：锯齿、方波的跳变处补一下，减少高音的混叠（Web Audio 的振荡器是限带的）
    static func blep(_ t: Double, _ dt: Double) -> Double {
        if t < dt { let x = t / dt; return x + x - x * x - 1 }
        if t > 1 - dt { let x = (t - 1) / dt; return x * x + x + x + 1 }
        return 0
    }

    // MARK: 几种基本的音（参数和网页端一样）

    static func tone(_ m: Mix, _ f: Double, _ t: Double, _ dur: Double, _ w: Wave = .sine, _ gain: Double = 0.3, slide: Double? = nil) {
        let g = gain * (m.jit?.gain ?? 1)
        let det = pow(2, (m.jit?.cents ?? 0) / 1200)
        let env = Env(pts: [(t, 0.0001), (t + 0.012, g), (t + dur, 0.0001)])
        let fe = slide.map { Env(pts: [(t, f), (t + dur, $0)]) }
        let s0 = m.idx(t), s1 = m.idx(t + dur + 0.03)
        m.ensure(s1)
        var ph = 0.0
        for k in s0..<s1 {
            let tt = Double(k) / rate
            let fr = (fe?.at(tt) ?? f) * det
            let dt = fr / rate
            m.out[k] += Float(osc(w, ph, dt) * env.at(tt))
            ph += dt
            if ph >= 1 { ph -= floor(ph) }
        }
    }

    static func brass(_ m: Mix, _ f: Double, _ t: Double, _ dur: Double, _ gain: Double) {
        let env = Env(pts: [(t, 0.0001), (t + 0.025, gain), (t + dur * 0.6, gain * 0.7), (t + dur, 0.0001)])
        let fe = Env(pts: [(t, f * 2), (t + 0.04, f * 7), (t + dur, f * 3)])
        let s0 = m.idx(t), s1 = m.idx(t + dur + 0.03)
        m.ensure(s1)
        var ph = 0.0
        var bq = Biquad()
        for k in s0..<s1 {
            let tt = Double(k) / rate
            if (k - s0) % 16 == 0 { bq.set(.lowpass, f: fe.at(tt), q: 1) }
            let dt = f / rate
            m.out[k] += Float(bq.run(osc(.sawtooth, ph, dt)) * env.at(tt))
            ph += dt
            if ph >= 1 { ph -= floor(ph) }
        }
    }

    static func soft(_ m: Mix, _ f: Double, _ t: Double, _ dur: Double, _ gain: Double, vib: Double = 0) {
        let env = Env(pts: [(t, 0.0001), (t + 0.03, gain), (t + dur * 0.5, gain * 0.6), (t + dur, 0.0001)])
        let s0 = m.idx(t), s1 = m.idx(t + dur + 0.03)
        m.ensure(s1)
        var ph = 0.0
        var bq = Biquad()
        bq.set(.lowpass, f: 1400, q: 1)
        for k in s0..<s1 {
            let tt = Double(k) / rate
            let cents = vib * sin(2 * Double.pi * 5 * (tt - t))
            let dt = f * pow(2, cents / 1200) / rate
            m.out[k] += Float(bq.run(osc(.triangle, ph, dt)) * env.at(tt))
            ph += dt
            if ph >= 1 { ph -= floor(ph) }
        }
    }

    static func noise(_ m: Mix, _ t: Double, _ dur: Double, _ gain: Double = 0.2, _ freq: Double = 2000, _ q: Double = 0.8,
                      _ type: Filter = .bandpass, sweep: Double? = nil) {
        let kf = pow(2, (m.jit?.cents ?? 0) / 1200)
        let g = gain * (m.jit?.gain ?? 1)
        let env = Env(pts: [(t, g), (t + dur, 0.0001)])
        let fe = Env(pts: [(t, freq * kf), (t + dur, (sweep ?? freq) * kf)])
        let s0 = m.idx(t), s1 = m.idx(t + dur + 0.02)
        m.ensure(s1)
        var bq = Biquad()
        for k in s0..<s1 {
            let tt = Double(k) / rate
            if (k - s0) % 16 == 0 { bq.set(type, f: fe.at(tt), q: q) }
            m.out[k] += Float(bq.run(Double.random(in: -1...1)) * env.at(tt))
        }
    }

    // MARK: 网页端 SFX 一个个照搬

    static let clinkNotes = [1318.5, 1480, 1661.2, 1975.5, 2217.5, 2637]

    static func render(_ name: String, arg: Double?, jitter: Jitter?) -> [Float]? {
        let m = Mix(jitter)
        let t = 0.01
        switch name {
        case "tap": noise(m, t, 0.035, 0.1, 3800, 1, .highpass)
        case "card": noise(m, t, 0.13, 0.2, 1100, 0.7, .bandpass, sweep: 4200)
        case "slap":
            noise(m, t, 0.04, 0.24, 1700, 1.3, .bandpass)
            noise(m, t, 0.012, 0.16, 5200, 0.9, .highpass)
            tone(m, 210, t, 0.05, .triangle, 0.1, slide: 130)
        case "riffle":
            var at = t
            for k in 0..<14 {
                noise(m, at, 0.008, 0.12, 2500 + Double.random(in: 0...1500), 1.6, .bandpass)
                at += (45 - 27 * Double(k) / 13) / 1000
            }
            noise(m, at + 0.02, 0.13, 0.2, 1100, 0.7, .bandpass, sweep: 4200)
        case "pluck":
            let f = arg ?? 523.25
            tone(m, f, t, 0.14, .triangle, 0.06)
            tone(m, f * 2, t, 0.1, .sine, 0.03)
        case "coin":
            let g = arg ?? 1
            tone(m, 1318.5, t, 0.12, .sine, 0.22 * g)
            tone(m, 1975.5, t + 0.07, 0.26, .sine, 0.2 * g)
        case "clink":
            let f = clinkNotes[max(0, min(Int(arg ?? 0), clinkNotes.count - 1))]
            tone(m, f, t, 0.07, .sine, 0.11)
            tone(m, f * 2.76, t, 0.04, .sine, 0.035)
        case "cash":
            noise(m, t, 0.035, 0.22, 4500, 0.8, .bandpass)
            tone(m, 1046.5, t + 0.03, 0.2, .triangle, 0.08)
            tone(m, 2093, t + 0.03, 0.35, .sine, 0.09)
            tone(m, 2637, t + 0.05, 0.4, .sine, 0.08)
        case "spend": tone(m, 587.3, t, 0.18, .triangle, 0.14, slide: 493.9)
        case "turn":
            tone(m, 783.99, t, 0.18, .sine, 0.2)
            tone(m, 1046.5, t + 0.11, 0.32, .sine, 0.2)
        case "set":
            let k = pow(2, ((arg ?? 1) - 1) * 2 / 12)
            for (i, f) in [523.25, 659.25, 783.99, 1046.5].enumerated() { tone(m, f * k, t + Double(i) * 0.075, i == 3 ? 0.5 : 0.3, .triangle, 0.17) }
        case "combo":
            let k = pow(2, min(arg ?? 2, 7) * 2 / 12)
            tone(m, 783.99 * k, t, 0.09, .triangle, 0.15)
            tone(m, 1174.7 * k, t + 0.06, 0.18, .sine, 0.13)
        case "sparkle":
            for (i, f) in [2093.0, 2637, 3136, 4186].enumerated() { tone(m, f, t + Double(i) * 0.045, 0.2, .sine, 0.05) }
        case "alert":
            tone(m, 880, t, 0.1, .square, 0.05)
            tone(m, 698.5, t + 0.12, 0.16, .square, 0.05)
        case "stamp":
            let k = pow(2, (arg ?? 0) * 2 / 12)
            tone(m, 150 * k, t, 0.24, .sine, 0.5, slide: 52 * k)
            tone(m, 300 * k, t, 0.12, .triangle, 0.22, slide: 130 * k)
            noise(m, t, 0.09, 0.22, 800, 0.6, .lowpass)
            noise(m, t, 0.012, 0.22, 2600, 0.9, .bandpass)
        case "sour": tone(m, 233.1, t, 0.3, .triangle, 0.12, slide: 185)
        case "error":
            tone(m, 233.1, t, 0.11, .triangle, 0.18)
            tone(m, 185, t + 0.1, 0.18, .triangle, 0.18)
        case "pop": tone(m, 660, t, 0.09, .sine, 0.14, slide: 990)
        case "swoosh": noise(m, t, 0.26, 0.11, 500, 0.9, .bandpass, sweep: 3200)
        case "tick": tone(m, 1760, t, 0.05, .sine, 0.08)
        case "win":
            for (i, f) in [523.25, 659.25, 783.99, 1046.5, 1318.5].enumerated() { tone(m, f, t + Double(i) * 0.09, i == 4 ? 0.9 : 0.26, .triangle, 0.2) }
            for f in [1046.5, 1318.5, 1568] { tone(m, f, t + 0.5, 0.9, .sine, 0.08) }
            noise(m, t + 0.45, 0.6, 0.05, 7000, 0.5, .highpass)
        case "victory":
            for d in [0, 0.13, 0.26] { brass(m, 392, t + d, 0.11, 0.08) }
            brass(m, 523.25, t + 0.4, 0.55, 0.07)
            brass(m, 659.25, t + 0.4, 0.55, 0.06)
            tone(m, 110, t + 0.4, 0.5, .sine, 0.4, slide: 55)
            tone(m, 220, t + 0.4, 0.25, .triangle, 0.18, slide: 110)
            for f in [523.25, 659.25, 783.99, 1046.5] { brass(m, f, t + 1, 1.4, 0.045) }
            for (i, f) in [2093.0, 2637, 3136, 4186, 3136, 4186].enumerated() { tone(m, f, t + 1 + Double(i) * 0.06, 0.4, .sine, 0.04) }
            noise(m, t + 0.95, 1.4, 0.05, 6000, 0.5, .highpass)
        case "defeat":
            tone(m, 98, t, 0.4, .sine, 0.4, slide: 70)
            tone(m, 196, t, 0.18, .triangle, 0.16, slide: 140)
            soft(m, 392, t + 0.16, 0.35, 0.11)
            soft(m, 311.13, t + 0.5, 0.8, 0.11, vib: 8)
        case "reel":
            noise(m, t, 0.02, 0.14, 4600, 2.2, .bandpass)
            tone(m, 2900, t, 0.018, .triangle, 0.025)
        case "lever":
            noise(m, t, 0.14, 0.22, 700, 0.8, .lowpass, sweep: 180)
            tone(m, 220, t + 0.04, 0.14, .triangle, 0.12, slide: 130)
        case "reelStop":
            tone(m, 170, t, 0.1, .sine, 0.32, slide: 85)
            tone(m, 340, t, 0.06, .triangle, 0.12, slide: 200)
            noise(m, t, 0.05, 0.16, 1500, 1, .bandpass)
        case "tease":
            tone(m, 392, t, 1.25, .triangle, 0.05, slide: 1175)
            tone(m, 587.3, t + 0.05, 1.2, .sine, 0.035, slide: 1760)
        case "chips":
            for k in 0..<4 { noise(m, t + Double(k) * 0.042 + Double.random(in: 0...0.01), 0.028, 0.16, 3000 + Double(k) * 420, 3, .bandpass) }
        case "double":
            let k = pow(2, max(0, (arg ?? 1) - 1) * 4 / 12)
            for (i, f) in [1046.5, 1318.5, 1568, 2093].enumerated() { tone(m, f * k, t + Double(i) * 0.06, i == 3 ? 0.4 : 0.2, .triangle, 0.16) }
        case "jackpot":
            let k = pow(2, ((arg ?? 1) - 1) * 2 / 12)
            for (i, f) in [1568, 1975.5, 2349.3, 3136, 2349.3, 3136].enumerated() { tone(m, f * k, t + Double(i) * 0.065, 0.42, .sine, 0.11) }
            for f in [523.25, 659.25, 783.99, 1046.5] { tone(m, f * k, t + 0.36, 0.9, .triangle, 0.07) }
            noise(m, t + 0.3, 0.6, 0.045, 8000, 0.5, .highpass)
        case "bust":
            tone(m, 392, t, 0.16, .triangle, 0.14, slide: 349.2)
            tone(m, 311.1, t + 0.15, 0.4, .triangle, 0.13, slide: 233.1)
        case "achieve":
            for (i, f) in [523.25, 783.99, 1046.5, 1318.5, 1568].enumerated() { tone(m, f, t + Double(i) * 0.07, i == 4 ? 0.7 : 0.22, .triangle, 0.15) }
            for f in [1046.5, 1568, 2093] { tone(m, f, t + 0.36, 0.8, .sine, 0.06) }
        case "boom":
            tone(m, 110, t, 0.5, .sine, 0.55, slide: 40)
            tone(m, 220, t, 0.3, .triangle, 0.24, slide: 80)
            noise(m, t, 0.015, 0.2, 1800, 0.8, .bandpass)
            noise(m, t, 0.5, 0.2, 900, 0.5, .lowpass, sweep: 120)
            noise(m, t + 0.02, 0.35, 0.06, 6000, 0.6, .highpass)
        default:
            return nil
        }
        // 总音量 0.22，再软削波（网页端总线上是压限器）
        return m.out.map { tanh($0 * master * 1.4) / 1.4 }
    }
}
