import AVFoundation

/// The tones while filming: he stands five metres away and may not see the screen. A short beep every second of the
/// countdown, a long high tone when filming starts, a falling pair when it has stopped. Heard with the silent switch
/// on too. The clips themselves are filmed without sound, so no tone
/// ends up in them.
final class FilmSounds: @unchecked Sendable {
    enum Tone { case beep, start, end }
    /// Off in tests and in the demo.
    private let on: Bool
    private let queue = DispatchQueue(label: "com.schabbauer.AMSFormCheck.tones", qos: .userInitiated)
    private var players: [Tone: AVAudioPlayer] = [:]

    init(on: Bool) { self.on = on }

    /// `listening`: the microphone is used too. `then` runs when the sound is set, on the main thread.
    func open(listening: Bool, then: @escaping @MainActor () -> Void) {
        guard on else { Task { @MainActor in then() }; return }
        queue.async { [self] in
            defer { Task { @MainActor in then() } }
            #if os(iOS)
            if listening {
                // Without the last option the tones would come out of the small speaker one holds to the ear.
                try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .videoRecording, options: [.duckOthers, .allowBluetoothA2DP, .defaultToSpeaker])
            } else {
                try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
            }
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            guard players.isEmpty else { return }
            players[.beep] = Self.player([(880, 0.16)])
            players[.start] = Self.player([(1320, 0.7)])
            players[.end] = Self.player([(1100, 0.22), (660, 0.45)])
        }
    }
    func play(_ tone: Tone) {
        guard on else { return }
        queue.async { [self] in
            #if os(iOS)
            // A phone call or another app may have taken the sound in between.
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            players[tone]?.currentTime = 0
            players[tone]?.play()
        }
    }
    func close() {
        guard on else { return }
        queue.async { [self] in
            players.values.forEach { $0.stop() }
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
        }
    }

    /// Plain tones as a small sound file made in memory: 16 bit, one channel.
    private static func player(_ notes: [(pitch: Double, seconds: Double)]) -> AVAudioPlayer? {
        let rate = 44_100.0
        var samples: [Int16] = []
        for note in notes {
            let n = Int(note.seconds * rate)
            for i in 0..<n {
                let t = Double(i) / rate, edge = min(1, min(t, note.seconds - t) / 0.012)       // no click at the ends
                let wave = sin(2 * .pi * note.pitch * t) + 0.35 * sin(6 * .pi * note.pitch * t)
                samples.append(Int16(max(-1, min(1, wave * 0.72 * edge)) * 32_000))
            }
        }
        var d = Data()
        func text(_ s: String) { d.append(contentsOf: s.utf8) }
        func four(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func two(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        text("RIFF"); four(36 + bytes); text("WAVEfmt "); four(16); two(1); two(1); four(Int(rate)); four(Int(rate) * 2); two(2); two(16)
        text("data"); four(bytes)
        samples.withUnsafeBufferPointer { d.append(Data(buffer: $0)) }
        let p = try? AVAudioPlayer(data: d, fileTypeHint: AVFileType.wav.rawValue)
        p?.volume = 1
        p?.prepareToPlay()
        return p
    }
}
