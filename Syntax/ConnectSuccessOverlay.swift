import SwiftUI

/// Petite animation « stylée » jouée juste après une connexion réussie (compte ou invité) :
/// un rond qui se dessine façon terminal, un check qui se trace, puis un fondu vers l'app.
/// Cohérent avec le reste de l'identité Syntax (accent rouge, police mono arrondie).
struct ConnectSuccessOverlay: View {
    @ObservedObject var app: AppModel

    @State private var ringProgress: CGFloat = 0
    @State private var checkProgress: CGFloat = 0
    @State private var scale: CGFloat = 0.82
    @State private var opacity: Double = 0
    @State private var labelOpacity: Double = 0

    var body: some View {
        ZStack {
            Term.background.opacity(0.98).ignoresSafeArea()

            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(Term.border, lineWidth: 3)
                        .frame(width: 84, height: 84)
                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(Term.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 84, height: 84)
                        .rotationEffect(.degrees(-90))
                    CheckmarkShape()
                        .trim(from: 0, to: checkProgress)
                        .stroke(Term.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .frame(width: 34, height: 26)
                }
                .scaleEffect(scale)

                Text(app.me?.kind == "user" ? "Connecté" : "Mode invité activé")
                    .font(Term.mono(15).weight(.semibold))
                    .foregroundColor(Term.text)
                    .opacity(labelOpacity)
            }
        }
        .opacity(opacity)
        .onAppear { animate() }
    }

    private func animate() {
        withAnimation(.easeOut(duration: 0.22)) { opacity = 1 }
        withAnimation(.easeOut(duration: 0.5)) { ringProgress = 1 }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.65).delay(0.25)) {
            scale = 1
            checkProgress = 1
        }
        withAnimation(.easeOut(duration: 0.3).delay(0.45)) { labelOpacity = 1 }

        Haptics.play(.success)

        Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            withAnimation(.easeInOut(duration: 0.3)) { opacity = 0 }
            try? await Task.sleep(nanoseconds: 300_000_000)
            app.justAuthenticated = false
        }
    }
}

private struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY + 2))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}
