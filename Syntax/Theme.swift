import SwiftUI
import UIKit

/// Identité Syntax : interface épurée, surfaces sobres et accent rouge.
/// Les couleurs s'adaptent au mode d'apparence choisi dans les réglages.
enum Term {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let background = adaptive(
        light: UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1),
        dark: UIColor(red: 0.035, green: 0.039, blue: 0.055, alpha: 1)
    )
    static let panel = adaptive(
        light: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
        dark: UIColor(red: 0.075, green: 0.082, blue: 0.105, alpha: 1)
    )
    static let panelElevated = adaptive(
        light: UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1),
        dark: UIColor(red: 0.115, green: 0.125, blue: 0.155, alpha: 1)
    )
    static let border = adaptive(
        light: UIColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 1),
        dark: UIColor(red: 0.19, green: 0.20, blue: 0.24, alpha: 1)
    )
    static let text = adaptive(
        light: UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1),
        dark: UIColor(red: 0.90, green: 0.91, blue: 0.93, alpha: 1)
    )
    static let muted = adaptive(
        light: UIColor(red: 0.38, green: 0.42, blue: 0.49, alpha: 1),
        dark: UIColor(red: 0.50, green: 0.55, blue: 0.62, alpha: 1)
    )
    /// Rouge Syntax : suffisamment contrasté en mode clair comme en mode sombre.
    static var accent: Color { AccentChoice.current.color }
    static var accentSoft: Color { accent.opacity(0.14) }
    static let onAccent = Color.white
    static let ok = adaptive(
        light: UIColor(red: 0.10, green: 0.55, blue: 0.30, alpha: 1),
        dark: UIColor(red: 0.29, green: 0.87, blue: 0.50, alpha: 1)
    )
    static let danger = Color.red

    /// Police système SF : lisible et proche des interfaces iOS modernes.
    static func mono(_ size: CGFloat = 15) -> Font {
        .system(size: size, weight: .regular, design: .rounded)
    }
}


/// Texte d'activité animé : un reflet discret traverse les lettres pendant qu'un outil travaille.
/// L'animation s'arrête naturellement dès que la ligne n'est plus rendue comme active.
struct ActivityShimmerText: View {
    let value: String
    var font: Font = Term.mono(11)

    var body: some View {
        TimelineView(.animation) { context in
            let progress = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.65) / 1.65

            Text(value)
                .font(font)
                .foregroundColor(Term.text)
                .overlay {
                    GeometryReader { geometry in
                        let textWidth = geometry.size.width
                        let bandWidth = max(34, textWidth * 0.42)
                        let travel = textWidth + bandWidth

                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .white.opacity(0.22), location: 0.30),
                                .init(color: .white.opacity(0.95), location: 0.50),
                                .init(color: .white.opacity(0.22), location: 0.70),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: bandWidth, height: geometry.size.height)
                        .offset(x: -bandWidth + CGFloat(progress) * travel)
                        .frame(width: textWidth, height: geometry.size.height, alignment: .leading)
                        .mask {
                            Text(value)
                                .font(font)
                                .frame(width: textWidth, height: geometry.size.height, alignment: .leading)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .clipped()
        }
        .accessibilityLabel(value)
    }
}

/// Style de bouton discret des actions sous les messages.
struct ActionChipButtonStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(active ? Term.accent : Term.muted)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? Term.accentSoft : Term.panelElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(active ? Term.accent.opacity(0.35) : Term.border.opacity(0.8), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// Pastille des boutons icône de l'en-tête : fond et contour de l'accent, toujours lisibles
/// (jamais grisés, même pendant une génération).
extension View {
    /// Bouton icône carré (36 pt), même style que les boutons de la barre de saisie.
    func headerIconChip() -> some View {
        self
            .frame(width: 36, height: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Term.panelElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Term.border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Bouton principal de l’identité Syntax.
struct AccentButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(Term.onAccent)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(enabled ? Term.accent : Term.muted.opacity(0.35))
            )
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
    }
}


/// Couleur d'accent choisie dans les réglages (rouge Syntax par défaut).
enum AccentChoice: String, CaseIterable, Identifiable {
    case yellow, red, green, blue, purple, pink, white, black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yellow: return "Jaune"
        case .red: return "Rouge"
        case .green: return "Vert"
        case .blue: return "Bleu"
        case .purple: return "Violet"
        case .pink: return "Rose"
        case .white: return "Blanc"
        case .black: return "Noir"
        }
    }

    var color: Color {
        switch self {
        case .yellow: return Color(red: 1.00, green: 0.84, blue: 0.04)
        case .red: return Color(red: 1.00, green: 0.27, blue: 0.27)
        case .green: return Color(red: 0.29, green: 0.87, blue: 0.50)
        case .blue: return Color(red: 0.25, green: 0.56, blue: 1.00)
        case .purple: return Color(red: 0.66, green: 0.42, blue: 1.00)
        case .pink: return Color(red: 1.00, green: 0.42, blue: 0.70)
        case .white: return Color(red: 0.96, green: 0.96, blue: 0.96)
        case .black: return Color(red: 0.12, green: 0.12, blue: 0.12)
        }
    }

    static var current: AccentChoice {
        AccentChoice(rawValue: UserDefaults.standard.string(forKey: AppSettings.accentKey) ?? "") ?? .red
    }
}

extension View {
    /// Bouton icône carré : même style que la barre de saisie (fond, contour, coins de 10).
    func squareChip(_ size: CGFloat = 36) -> some View {
        self
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
