import SwiftUI

/// Grille 2×4 : le rendu est SwiftUI, mais les touches passent par une
/// UIView multitouch posée par-dessus — déclenchement au touch-down
/// (un Button SwiftUI ne déclenche qu'au relâchement) et accords possibles
/// (kick + hat simultanés).
struct PadGridView: View {
    @EnvironmentObject private var machine: DrumMachine

    private let spacing: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let cellWidth = (geo.size.width - spacing) / 2
            let cellHeight = (geo.size.height - 3 * spacing) / 4
            VStack(spacing: spacing) {
                ForEach(0..<4) { row in
                    HStack(spacing: spacing) {
                        ForEach(0..<2) { col in
                            PadView(index: row * 2 + col)
                                .frame(width: cellWidth, height: cellHeight)
                        }
                    }
                }
            }
            .overlay {
                MultitouchView(
                    padIndex: { point in Self.padIndex(at: point, in: geo.size) },
                    onDown: { machine.padDown($0) },
                    onUp: { machine.padUp($0) }
                )
            }
        }
    }

    private static func padIndex(at point: CGPoint, in size: CGSize) -> Int {
        let col = min(max(Int(point.x / (size.width / 2)), 0), 1)
        let row = min(max(Int(point.y / (size.height / 4)), 0), 3)
        return row * 2 + col
    }
}

struct PadView: View {
    @EnvironmentObject private var machine: DrumMachine
    let index: Int

    private static let colors: [Color] = [
        .orange, .pink, .yellow, .mint, .purple, .teal, .indigo, .red,
    ]

    var body: some View {
        let pressed = machine.activePads.contains(index)
        let color = Self.colors[index]

        RoundedRectangle(cornerRadius: 18)
            .fill(color.opacity(pressed ? 0.95 : 0.72))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(
                        machine.armed ? Color.red.opacity(0.6) : Color.white.opacity(0.15),
                        lineWidth: machine.armed ? 2.5 : 1.5
                    )
            )
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(machine.padName(index))
                        .font(.headline)
                    Text("Pad \(index + 1)")
                        .font(.caption2)
                        .opacity(0.6)
                }
                .foregroundStyle(.white)
                .padding(12)
            }
            .scaleEffect(pressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.08), value: pressed)
    }
}

/// Capture UIKit des touches : `touchesBegan` déclenche le son immédiatement,
/// avec suivi par doigt pour le multitouch.
private struct MultitouchView: UIViewRepresentable {
    let padIndex: (CGPoint) -> Int
    let onDown: (Int) -> Void
    let onUp: (Int) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        configure(view)
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        configure(view)
    }

    private func configure(_ view: TouchView) {
        view.padIndex = padIndex
        view.onDown = onDown
        view.onUp = onUp
    }

    final class TouchView: UIView {
        var padIndex: ((CGPoint) -> Int)?
        var onDown: ((Int) -> Void)?
        var onUp: ((Int) -> Void)?

        private var touchPads: [ObjectIdentifier: Int] = [:]

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                guard let pad = padIndex?(touch.location(in: self)) else { continue }
                touchPads[ObjectIdentifier(touch)] = pad
                onDown?(pad)
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            release(touches)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            release(touches)
        }

        private func release(_ touches: Set<UITouch>) {
            for touch in touches {
                if let pad = touchPads.removeValue(forKey: ObjectIdentifier(touch)) {
                    onUp?(pad)
                }
            }
        }
    }
}
