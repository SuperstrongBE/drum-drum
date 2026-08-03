import AVFoundation
import SwiftUI

/// Modal d'enregistrement pour un pad : capture micro avec forme d'onde en
/// direct, puis crop de la prise (deux poignées) avant sauvegarde.
struct RecordView: View {
    @EnvironmentObject private var machine: DrumMachine
    @Environment(\.dismiss) private var dismiss

    let pad: Int

    private enum Phase {
        case ready, recording, cropping
    }

    @State private var phase: Phase = .ready
    @State private var liveLevels: [Float] = []
    @State private var recordStart: Date?
    @State private var tempURL: URL?
    @State private var recordedBuffer: AVAudioPCMBuffer?
    @State private var waveform: [Float] = []
    @State private var cropStart: Double = 0
    @State private var cropEnd: Double = 1

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                waveformCard
                selectionInfo
                Spacer()
                controls
            }
            .padding(20)
            .background(Color(red: 0.07, green: 0.07, blue: 0.09).ignoresSafeArea())
            .navigationTitle("Enregistrer · Pad \(pad + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(phase == .recording)
        .onDisappear { cleanup() }
    }

    // MARK: - Forme d'onde

    private var waveformCard: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Color.white.opacity(0.06))
            .frame(height: 200)
            .overlay {
                switch phase {
                case .ready:
                    VStack(spacing: 8) {
                        Image(systemName: "mic.fill")
                            .font(.largeTitle)
                        Text("Prêt à enregistrer")
                            .font(.subheadline)
                    }
                    .foregroundStyle(.gray)
                case .recording:
                    liveWaveform
                        .padding(12)
                case .cropping:
                    WaveformCropView(samples: waveform, start: $cropStart, end: $cropEnd)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 20)
                }
            }
    }

    private var liveWaveform: some View {
        Canvas { context, size in
            let maxBars = 60
            let levels = liveLevels.suffix(maxBars)
            let barWidth = size.width / CGFloat(maxBars)
            for (i, level) in levels.enumerated() {
                let height = max(3, CGFloat(level) * size.height * 0.9)
                let x = size.width - CGFloat(levels.count - i) * barWidth
                let rect = CGRect(x: x, y: (size.height - height) / 2,
                                  width: barWidth * 0.6, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(.red))
            }
        }
    }

    @ViewBuilder
    private var selectionInfo: some View {
        if phase == .cropping, let buffer = recordedBuffer {
            let total = Double(buffer.frameLength) / buffer.format.sampleRate
            Text(String(format: "%.2f s → %.2f s · sélection %.2f s",
                        cropStart * total, cropEnd * total, (cropEnd - cropStart) * total))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.gray)
        }
    }

    // MARK: - Contrôles

    @ViewBuilder
    private var controls: some View {
        switch phase {
        case .ready:
            Button {
                startRecording()
            } label: {
                Label("Enregistrer", systemImage: "record.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .background(Color.red, in: Capsule())
                    .foregroundStyle(.white)
            }

        case .recording:
            VStack(spacing: 14) {
                if let start = recordStart {
                    Text(start, style: .timer)
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(.red)
                }
                Button {
                    stopRecording()
                } label: {
                    Label("Stop", systemImage: "stop.circle.fill")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .background(Color.white.opacity(0.15), in: Capsule())
                        .foregroundStyle(.white)
                }
            }

        case .cropping:
            HStack(spacing: 12) {
                Button {
                    previewSelection()
                } label: {
                    Label("Écouter", systemImage: "play.circle.fill")
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white)
                }

                Button {
                    reRecord()
                } label: {
                    Image(systemName: "arrow.counterclockwise.circle")
                        .font(.title2)
                        .padding(10)
                        .background(Color.white.opacity(0.12), in: Circle())
                        .foregroundStyle(.white)
                }

                Spacer()

                Button {
                    save()
                } label: {
                    Label("Assigner au pad", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color.orange, in: Capsule())
                        .foregroundStyle(.black)
                }
            }
        }
    }

    // MARK: - Actions

    private func startRecording() {
        AVAudioApplication.requestRecordPermission { granted in
            Task { @MainActor in
                guard granted else { return }
                let url = machine.tempRecordingURL()
                do {
                    try machine.audio.startRecording(to: url) { level in
                        liveLevels.append(level)
                    }
                    tempURL = url
                    liveLevels = []
                    recordStart = Date()
                    phase = .recording
                } catch {
                    print("Enregistrement : \(error)")
                }
            }
        }
    }

    private func stopRecording() {
        machine.audio.stopRecording()
        guard let url = tempURL,
              let buffer = machine.audio.buffer(from: url),
              buffer.frameLength > 0
        else {
            phase = .ready
            return
        }
        recordedBuffer = buffer
        waveform = Self.downsample(buffer, bins: 200)
        cropStart = 0
        cropEnd = 1
        phase = .cropping
    }

    private func previewSelection() {
        guard let buffer = recordedBuffer,
              let segment = machine.audio.segment(of: buffer,
                                                  startFraction: cropStart,
                                                  endFraction: cropEnd)
        else { return }
        machine.audio.preview(buffer: segment)
    }

    private func reRecord() {
        if let url = tempURL {
            try? FileManager.default.removeItem(at: url)
        }
        tempURL = nil
        recordedBuffer = nil
        waveform = []
        phase = .ready
    }

    private func save() {
        guard let buffer = recordedBuffer,
              let segment = machine.audio.segment(of: buffer,
                                                  startFraction: cropStart,
                                                  endFraction: cropEnd)
        else { return }
        machine.saveRecording(segment, to: pad)
        dismiss()
    }

    private func cleanup() {
        if phase == .recording {
            machine.audio.stopRecording()
        }
        if let url = tempURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Pic par bin sur le canal 0, normalisé pour l'affichage.
    private static func downsample(_ buffer: AVAudioPCMBuffer, bins: Int) -> [Float] {
        guard let data = buffer.floatChannelData?[0] else { return [] }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return [] }
        let perBin = max(1, frames / bins)
        var out: [Float] = []
        out.reserveCapacity(bins)
        var i = 0
        while i < frames {
            var peak: Float = 0
            let end = min(i + perBin, frames)
            for j in i..<end {
                peak = max(peak, abs(data[j]))
            }
            out.append(peak)
            i = end
        }
        let maxPeak = out.max() ?? 1
        return maxPeak > 0 ? out.map { $0 / maxPeak } : out
    }
}

/// Forme d'onde avec deux poignées de crop draggables.
struct WaveformCropView: View {
    let samples: [Float]
    @Binding var start: Double
    @Binding var end: Double

    /// Sélection minimale (fraction de la durée totale).
    private let minSpan = 0.02

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack {
                Canvas { context, size in
                    let count = max(samples.count, 1)
                    let barWidth = size.width / CGFloat(count)
                    for (i, sample) in samples.enumerated() {
                        let fraction = Double(i) / Double(count)
                        let height = max(2, CGFloat(sample) * size.height)
                        let rect = CGRect(x: CGFloat(i) * barWidth,
                                          y: (size.height - height) / 2,
                                          width: barWidth * 0.7,
                                          height: height)
                        let inSelection = fraction >= start && fraction <= end
                        context.fill(Path(roundedRect: rect, cornerRadius: barWidth * 0.3),
                                     with: .color(inSelection ? .orange : .white.opacity(0.18)))
                    }
                }

                handle
                    .position(x: CGFloat(start) * width, y: geo.size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                start = min(max(0, Double(value.location.x / width)), end - minSpan)
                            }
                    )

                handle
                    .position(x: CGFloat(end) * width, y: geo.size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                end = max(min(1, Double(value.location.x / width)), start + minSpan)
                            }
                    )
            }
        }
    }

    private var handle: some View {
        ZStack {
            Capsule()
                .fill(Color.white)
                .frame(width: 3)
            Circle()
                .fill(Color.white)
                .frame(width: 18, height: 18)
                .shadow(radius: 2)
        }
        .frame(width: 44)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}
