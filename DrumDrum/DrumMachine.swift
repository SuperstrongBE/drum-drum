import AVFoundation
import SwiftUI

struct Recording: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var fileName: String
    var duration: Double
}

/// Pad ciblé par la modal d'enregistrement.
struct RecordTarget: Identifiable {
    let pad: Int
    var id: Int { pad }
}

/// État de la machine : pads, enregistrements, assignations, persistance.
@MainActor
final class DrumMachine: ObservableObject {
    let audio = AudioEngine()

    @Published private(set) var recordings: [Recording] = []
    @Published private(set) var assignments: [Int: UUID] = [:]
    @Published private(set) var armed = false
    @Published var recordTarget: RecordTarget?
    @Published private(set) var activePads: Set<Int> = []

    private let recordingsDir: URL
    private let libraryURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        recordingsDir = docs.appendingPathComponent("Recordings", isDirectory: true)
        libraryURL = docs.appendingPathComponent("library.json")
        try? FileManager.default.createDirectory(at: recordingsDir, withIntermediateDirectories: true)
        loadLibrary()
    }

    // MARK: - Interaction pads

    func padDown(_ index: Int) {
        if armed {
            activePads.insert(index)
            armed = false
            recordTarget = RecordTarget(pad: index)
            return
        }
        // Chemin critique : le son part avant toute invalidation SwiftUI.
        audio.trigger(index)
        activePads.insert(index)
    }

    func padUp(_ index: Int) {
        activePads.remove(index)
    }

    func padName(_ index: Int) -> String {
        if let id = assignments[index],
           let recording = recordings.first(where: { $0.id == id }) {
            return recording.name
        }
        return DefaultKit.names[index]
    }

    func toggleRecordMode() {
        armed.toggle()
    }

    // MARK: - Bibliothèque

    func assign(_ recording: Recording, to pad: Int) {
        assignments[pad] = recording.id
        audio.load(url: fileURL(recording), into: pad)
        saveLibrary()
    }

    func resetPad(_ pad: Int) {
        assignments[pad] = nil
        audio.loadDefault(pad: pad)
        saveLibrary()
    }

    func delete(_ recording: Recording) {
        for (pad, id) in assignments where id == recording.id {
            assignments[pad] = nil
            audio.loadDefault(pad: pad)
        }
        recordings.removeAll { $0.id == recording.id }
        try? FileManager.default.removeItem(at: fileURL(recording))
        saveLibrary()
    }

    func preview(_ recording: Recording) {
        audio.preview(url: fileURL(recording))
    }

    // MARK: - Enregistrement (modal Record)

    /// Fichier brut temporaire de la session d'enregistrement, supprimé par la modal.
    func tempRecordingURL() -> URL {
        recordingsDir.appendingPathComponent("temp-\(UUID().uuidString).caf")
    }

    /// Sauvegarde le buffer croppé, l'ajoute à la bibliothèque et l'assigne au pad.
    func saveRecording(_ buffer: AVAudioPCMBuffer, to pad: Int) {
        let fileName = UUID().uuidString + ".caf"
        let url = recordingsDir.appendingPathComponent(fileName)
        do {
            try audio.write(buffer, to: url)
        } catch {
            print("Sauvegarde : \(error)")
            return
        }
        let recording = Recording(id: UUID(),
                                  name: "Rec \(recordings.count + 1)",
                                  fileName: fileName,
                                  duration: Double(buffer.frameLength) / buffer.format.sampleRate)
        recordings.append(recording)
        assign(recording, to: pad)
    }

    // MARK: - Persistance

    private struct LibraryFile: Codable {
        var recordings: [Recording]
        var assignments: [Int: UUID]
    }

    private func fileURL(_ recording: Recording) -> URL {
        recordingsDir.appendingPathComponent(recording.fileName)
    }

    private func saveLibrary() {
        let data = LibraryFile(recordings: recordings, assignments: assignments)
        try? JSONEncoder().encode(data).write(to: libraryURL)
    }

    private func loadLibrary() {
        guard let data = try? Data(contentsOf: libraryURL),
              let file = try? JSONDecoder().decode(LibraryFile.self, from: data)
        else { return }
        recordings = file.recordings.filter {
            FileManager.default.fileExists(atPath: recordingsDir.appendingPathComponent($0.fileName).path)
        }
        for (pad, id) in file.assignments {
            if let recording = recordings.first(where: { $0.id == id }) {
                assignments[pad] = id
                audio.load(url: fileURL(recording), into: pad)
            }
        }
    }
}
