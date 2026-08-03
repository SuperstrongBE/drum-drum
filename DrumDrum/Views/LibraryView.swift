import SwiftUI

/// Bibliothèque : préécoute, réassignation aux pads, suppression,
/// et retour au son par défaut pour chaque pad.
struct LibraryView: View {
    @EnvironmentObject private var machine: DrumMachine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Enregistrements") {
                    if machine.recordings.isEmpty {
                        Text("Aucun enregistrement. Ferme cette vue, active REC puis tape un pad.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(machine.recordings) { recording in
                        HStack(spacing: 12) {
                            Button {
                                machine.preview(recording)
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading) {
                                Text(recording.name)
                                Text(String(format: "%.1f s", recording.duration))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Menu {
                                ForEach(0..<AudioEngine.padCount, id: \.self) { pad in
                                    Button("Pad \(pad + 1) · \(machine.padName(pad))") {
                                        machine.assign(recording, to: pad)
                                    }
                                }
                            } label: {
                                Label("Assigner", systemImage: "square.grid.2x2")
                                    .font(.subheadline)
                            }
                        }
                    }
                    .onDelete { indexSet in
                        let toDelete = indexSet.map { machine.recordings[$0] }
                        for recording in toDelete {
                            machine.delete(recording)
                        }
                    }
                }

                Section("Pads") {
                    ForEach(0..<AudioEngine.padCount, id: \.self) { pad in
                        HStack {
                            Text("Pad \(pad + 1)")
                            Spacer()
                            Text(machine.padName(pad))
                                .foregroundStyle(.secondary)
                            if machine.assignments[pad] != nil {
                                Button("Défaut") {
                                    machine.resetPad(pad)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Bibliothèque")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
    }
}
