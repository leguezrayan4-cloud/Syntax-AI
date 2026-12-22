import SwiftUI

/// Écran de démarrage épuré : arc indigo animé et titre serif.
struct LoadingScreen: View {
    @State private var spin = false
    @State private var revealed = false

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()

            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(Term.border, lineWidth: 4)
                        .frame(width: 58, height: 58)

                    Circle()
                        .trim(from: 0.1, to: 0.72)
                        .stroke(Term.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .frame(width: 58, height: 58)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .animation(.linear(duration: 1.25).repeatForever(autoreverses: false), value: spin)
                }

                Text("Syntax")
                    .font(Term.display(30))
                    .foregroundStyle(Term.text)
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed ? 0 : 8)
                    .animation(Motion.gentle.delay(0.1), value: revealed)
            }
        }
        .onAppear {
            spin = true
            revealed = true
        }
        .accessibilityLabel("Syntax, chargement")
    }
}

/// Libellé animé discret pour les états en cours.
struct ActivityLabel: View {
    let text: String
    let running: Bool
    let animated: Bool
    let baseColor: Color

    var body: some View {
        if animated {
            TimelineView(.animation) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2
                Text(text)
                    .foregroundColor(baseColor)
                    .opacity(running ? 0.58 + 0.42 * abs(sin(phase * 2 * Double.pi)) : 1)
            }
        } else {
            Text(text)
                .foregroundColor(baseColor)
        }
    }
}
