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
