import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var machine: DrumMachine
    @State private var showLibrary = false

    var body: some View {
        VStack(spacing: 14) {
            header
            PadGridView()
            controls
        }
        .padding(16)
        .background(Color(red: 0.07, green: 0.07, blue: 0.09).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showLibrary) {
            LibraryView()
        }
        .sheet(item: $machine.recordTarget) { target in
            RecordView(pad: target.pad)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("DRUM·DRUM")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Spacer()
            Text(String(format: "sortie ≈ %.1f ms · buffer %.1f ms",
                        machine.audio.outputLatencyMs, machine.audio.bufferMs))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.gray)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                machine.toggleRecordMode()
            } label: {
                Label("REC", systemImage: "record.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        machine.armed ? Color.red : Color.white.opacity(0.1),
                        in: Capsule()
                    )
                    .foregroundStyle(.white)
            }

            Text(statusText)
                .font(.caption)
                .foregroundStyle(.gray)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                showLibrary = true
            } label: {
                Label("Bibliothèque", systemImage: "music.note.list")
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.1), in: Capsule())
                    .foregroundStyle(.white)
            }
        }
    }

    private var statusText: String {
        if machine.armed {
            return "Choisis le pad à enregistrer"
        }
        return "Tape les pads pour jouer"
    }
}
