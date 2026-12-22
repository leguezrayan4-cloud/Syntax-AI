import SwiftUI

/// Animation de bienvenue après connexion : anneau vert sauge et validation souple.
struct ConnectSuccessOverlay: View {
    @ObservedObject var app: AppModel

    @State private var ringProgress: CGFloat = 0
    @State private var checkProgress: CGFloat = 0
    @State private var scale: CGFloat = 0.86
    @State private var opacity: Double = 0
    @State private var labelOpacity: Double = 0

    var body: some View {
        ZStack {
            Term.background.opacity(0.98).ignoresSafeArea()

            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(Term.border, lineWidth: 4)
                        .frame(width: 88, height: 88)

                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(Term.ok, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .frame(width: 88, height: 88)
                        .rotationEffect(.degrees(-90))

                    CheckmarkShape()
                        .trim(from: 0, to: checkProgress)
                        .stroke(Term.ok, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                        .frame(width: 34, height: 26)
                }
                .scaleEffect(scale)

                Text(app.me?.kind == "user" ? "Connecté" : "Mode invité activé")
                    .font(Term.display(20, weight: .medium))
                    .foregroundStyle(Term.text)
                    .opacity(labelOpacity)
            }
        }
        .opacity(opacity)
        .onAppear { animate() }
    }

    private func animate() {
        withAnimation(Motion.gentle) { opacity = 1 }
        withAnimation(.easeOut(duration: 0.48)) { ringProgress = 1 }
        withAnimation(Motion.crisp.delay(0.22)) {
            scale = 1
            checkProgress = 1
        }
        withAnimation(Motion.gentle.delay(0.38)) { labelOpacity = 1 }

        Haptics.play(.success)

        Task {
            try? await Task.sleep(nanoseconds: 1_050_000_000)
            withAnimation(.easeInOut(duration: 0.28)) { opacity = 0 }
            try? await Task.sleep(nanoseconds: 280_000_000)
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
