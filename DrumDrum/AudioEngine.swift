import AVFoundation

/// Moteur audio temps réel.
///
/// Chemin critique tap → son :
/// - les 8 sons sont des `AVAudioPCMBuffer` décodés en RAM (aucune lecture disque au tap),
/// - un `AVAudioPlayerNode` par pad, attaché et déjà en `play()` en permanence,
/// - le tap ne fait qu'un `scheduleBuffer(.interrupts)`, qui démarre au prochain cycle E/S,
/// - la session demande des buffers matériels de ~5 ms.
final class AudioEngine: ObservableObject {
    static let padCount = 8

    /// Format canonique : tous les buffers y sont convertis à l'assignation,
    /// jamais au moment du tap.
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!

    private(set) var outputLatencyMs = 0.0
    private(set) var bufferMs = 0.0

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private let previewPlayer = AVAudioPlayerNode()
    private var buffers: [AVAudioPCMBuffer?]
    private let defaultBuffers: [AVAudioPCMBuffer]
    private var recordingFile: AVAudioFile?

    init() {
        buffers = Array(repeating: nil, count: Self.padCount)
        defaultBuffers = DefaultKit.makeBuffers(format: format)

        configureSession()
        buildGraph()
        start()

        for pad in 0..<Self.padCount {
            buffers[pad] = defaultBuffers[pad]
        }

        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.start()
        }
    }

    // MARK: - Lecture

    func trigger(_ pad: Int) {
        guard let buffer = buffers[pad] else { return }
        let player = players[pad]
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    func preview(url: URL) {
        guard let buffer = loadBuffer(url: url) else { return }
        previewPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !previewPlayer.isPlaying { previewPlayer.play() }
    }

    // MARK: - Assignation

    func load(url: URL, into pad: Int) {
        if let buffer = loadBuffer(url: url) {
            buffers[pad] = buffer
        }
    }

    func loadDefault(pad: Int) {
        buffers[pad] = defaultBuffers[pad]
    }

    // MARK: - Enregistrement micro

    /// `onLevel` reçoit le pic de chaque buffer capturé (sur le main thread),
    /// pour afficher une forme d'onde en direct pendant l'enregistrement.
    func startRecording(to url: URL, onLevel: ((Float) -> Void)? = nil) throws {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        recordingFile = try AVAudioFile(forWriting: url, settings: inputFormat.settings)
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            try? self?.recordingFile?.write(from: buffer)
            if let onLevel, let data = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                var peak: Float = 0
                for i in 0..<Int(buffer.frameLength) {
                    peak = max(peak, abs(data[i]))
                }
                DispatchQueue.main.async { onLevel(peak) }
            }
        }
    }

    func stopRecording() {
        engine.inputNode.removeTap(onBus: 0)
        recordingFile = nil
    }

    static func duration(of url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    // MARK: - Édition (crop)

    /// Charge un fichier en buffer au format canonique (pour la vue de crop).
    func buffer(from url: URL) -> AVAudioPCMBuffer? {
        loadBuffer(url: url)
    }

    func preview(buffer: AVAudioPCMBuffer) {
        previewPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !previewPlayer.isPlaying { previewPlayer.play() }
    }

    /// Extrait la tranche [startFraction, endFraction] d'un buffer.
    func segment(of buffer: AVAudioPCMBuffer,
                 startFraction: Double,
                 endFraction: Double) -> AVAudioPCMBuffer? {
        let total = Int(buffer.frameLength)
        let startFrame = max(0, Int(Double(total) * startFraction))
        let endFrame = min(total, Int(Double(total) * endFraction))
        let count = endFrame - startFrame
        guard count > 0,
              let channels = buffer.floatChannelData,
              let out = AVAudioPCMBuffer(pcmFormat: buffer.format,
                                         frameCapacity: AVAudioFrameCount(count))
        else { return nil }
        out.frameLength = AVAudioFrameCount(count)
        for channel in 0..<Int(buffer.format.channelCount) {
            out.floatChannelData![channel].update(from: channels[channel] + startFrame, count: count)
        }
        return out
    }

    func write(_ buffer: AVAudioPCMBuffer, to url: URL) throws {
        let file = try AVAudioFile(forWriting: url, settings: buffer.format.settings)
        try file.write(from: buffer)
    }

    // MARK: - Privé

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setPreferredSampleRate(48_000)
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
        } catch {
            print("Session audio : \(error)")
        }
        outputLatencyMs = session.outputLatency * 1000
        bufferMs = session.ioBufferDuration * 1000
    }

    private func buildGraph() {
        for _ in 0..<Self.padCount {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        engine.attach(previewPlayer)
        engine.connect(previewPlayer, to: engine.mainMixerNode, format: format)
        // Initialise l'entrée micro avant le démarrage, pour pouvoir poser un tap
        // d'enregistrement sans redémarrer le moteur.
        _ = engine.inputNode.outputFormat(forBus: 0)
        engine.prepare()
    }

    private func start() {
        do {
            try engine.start()
            for player in players { player.play() }
            previewPlayer.play()
        } catch {
            print("Démarrage moteur : \(error)")
        }
    }

    private func loadBuffer(url: URL) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url),
              let raw = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                         frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: raw)) != nil
        else { return nil }
        return convert(raw)
    }

    private func convert(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if source.format == format { return source }
        guard let converter = AVAudioConverter(from: source.format, to: format) else { return nil }
        let ratio = format.sampleRate / source.format.sampleRate
        let capacity = AVAudioFrameCount(Double(source.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var consumed = false
        converter.convert(to: output, error: nil) { _, status in
            if consumed {
                status.pointee = .endOfStream
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return source
        }
        return output.frameLength > 0 ? output : nil
    }
}
