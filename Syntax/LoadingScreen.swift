import SwiftUI

/// Animation de reflet lumineux qui balaie le texte de gauche à droite.
/// Utilisée sur le logo de démarrage et sur les activités pendant leur exécution.
struct ShimmerText: View {
    let text: String
    var baseColor: Color = Term.muted
    var duration: Double = 2.4

    var body: some View {
        TimelineView(.animation) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: duration) / duration

            Text(text)
                .foregroundColor(baseColor.opacity(0.58))
                .overlay {
                    GeometryReader { geometry in
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0.04), location: 0),
                                .init(color: .white.opacity(0.32), location: 0.34),
                                .init(color: .white, location: 0.5),
                                .init(color: .white.opacity(0.32), location: 0.66),
                                .init(color: .white.opacity(0.04), location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: max(geometry.size.width * 0.72, 36))
                        .offset(x: (geometry.size.width + max(geometry.size.width * 0.72, 36)) * phase
                                - max(geometry.size.width * 0.72, 36))
                        .mask(Text(text))
                    }
                }
                .clipped()
        }
        .accessibilityLabel(text)
    }
}

/// Écran de démarrage : le reflet lumineux traverse continuellement le nom Syntax.
struct LoadingScreen: View {
    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            ShimmerText(text: "Syntax", baseColor: Term.muted, duration: 2.4)
                .font(Term.mono(36).weight(.bold))
                .accessibilityLabel("Syntax, chargement")
        }
    }
}

/// Conservé pour les éventuels autres usages historiques.
struct ActivityLabel: View {
    let text: String
    let running: Bool
    let animated: Bool
    let baseColor: Color

    var body: some View {
        if animated && running {
            ShimmerText(text: text, baseColor: baseColor)
        } else {
            Text(text).foregroundColor(baseColor)
        }
    }
}
