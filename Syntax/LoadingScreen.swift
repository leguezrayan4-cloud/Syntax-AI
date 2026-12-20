import SwiftUI

/// Écran de démarrage : le nom « Syntax » se révèle de gauche à droite, puis un reflet
/// lumineux le parcourt en boucle (même animation que les lignes d'activité du chat).
struct LoadingScreen: View {
    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            ActivityLabel(text: "Syntax", running: true, animated: true, baseColor: Term.muted)
                .font(Term.mono(36).weight(.bold))
                .accessibilityLabel("Syntax, chargement")
        }
    }
}

/// Libellé façon terminal : quand `animated` est vrai, le texte pulse doucement.
struct ActivityLabel: View {
    let text: String
    let running: Bool
    let animated: Bool
    let baseColor: Color

    var body: some View {
        if animated {
            TimelineView(.animation) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                Text(text)
                    .foregroundColor(baseColor)
                    .opacity(running ? 0.55 + 0.45 * abs(sin(phase * 2 * Double.pi)) : 1)
            }
        } else {
            Text(text)
                .foregroundColor(baseColor)
        }
    }
}
