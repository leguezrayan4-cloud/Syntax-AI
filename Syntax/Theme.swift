import SwiftUI
import UIKit

/// Identité visuelle éditoriale (style Cadence) : papier chaud en mode clair,
/// ardoise profonde en mode sombre, bordures fines et animations spring douces.
enum Term {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let background = adaptive(
        light: UIColor(red: 0.968, green: 0.961, blue: 0.945, alpha: 1), // #F7F5F1 papier chaud
        dark:  UIColor(red: 0.075, green: 0.082, blue: 0.098, alpha: 1)  // #131519 ardoise profonde
    )
    static let panel = adaptive(
        light: UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1), // #FFFFFF
        dark:  UIColor(red: 0.118, green: 0.129, blue: 0.153, alpha: 1)  // #1E2127
    )
    static let panelElevated = adaptive(
        light: UIColor(red: 0.945, green: 0.938, blue: 0.922, alpha: 1),
        dark:  UIColor(red: 0.150, green: 0.164, blue: 0.194, alpha: 1)
    )
    static let border = adaptive(
        light: UIColor(red: 0.890, green: 0.882, blue: 0.860, alpha: 1), // #E3E1DB hairline
        dark:  UIColor(red: 0.185, green: 0.198, blue: 0.228, alpha: 1)  // #2F333A
    )
    static let text = adaptive(
        light: UIColor(red: 0.110, green: 0.125, blue: 0.160, alpha: 1), // #1C2029 encre
        dark:  UIColor(red: 0.935, green: 0.940, blue: 0.950, alpha: 1)
    )
    static let muted = adaptive(
        light: UIColor(red: 0.440, green: 0.460, blue: 0.505, alpha: 1),
        dark:  UIColor(red: 0.560, green: 0.585, blue: 0.630, alpha: 1)
    )

    static var accent: Color { AccentChoice.current.color }
    static var accentSoft: Color { accent.opacity(0.12) }
    static let onAccent = Color.white

    static let ok = adaptive(
        light: UIColor(red: 0.255, green: 0.525, blue: 0.405, alpha: 1), // #418667 vert sauge
        dark:  UIColor(red: 0.415, green: 0.725, blue: 0.575, alpha: 1)
    )
    static let danger = adaptive(
        light: UIColor(red: 0.745, green: 0.235, blue: 0.235, alpha: 1),
        dark:  UIColor(red: 0.910, green: 0.420, blue: 0.420, alpha: 1)
    )

    /// Typographie douce et lisible, fidèle au style éditorial.
    static func mono(_ size: CGFloat = 15) -> Font {
        .system(size: size, weight: .regular, design: .rounded)
    }

    static func display(_ size: CGFloat = 24, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

/// Courbes d'animation partagées dans toute l'application.
enum Motion {
    static let crisp = Animation.spring(response: 0.34, dampingFraction: 0.78)
    static let gentle = Animation.easeOut(duration: 0.28)
}

/// Reflet discret animé pendant qu'un outil travaille.
struct ActivityShimmerText: View {
    let value: String
    var font: Font = Term.mono(11)

    var body: some View {
        TimelineView(.animation) { context in
            let progress = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.8) / 1.8

            Text(value)
                .font(font)
                .foregroundColor(Term.muted)
                .overlay {
                    GeometryReader { geometry in
                        let textWidth = geometry.size.width
                        let bandWidth = max(36, textWidth * 0.42)
                        let travel = textWidth + bandWidth

                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: Term.accent.opacity(0.35), location: 0.35),
                                .init(color: Term.text.opacity(0.85), location: 0.50),
                                .init(color: Term.accent.opacity(0.35), location: 0.65),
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

/// Style de bouton discret (actions sous les messages) façon pastille éditoriale.
struct ActionChipButtonStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(active ? Term.accent : Term.muted)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(active ? Term.accentSoft : Term.panel)
            )
            .overlay(
                Capsule()
                    .strokeBorder(active ? Term.accent.opacity(0.4) : Term.border, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Motion.crisp, value: configuration.isPressed)
    }
}

/// Bouton principal plein avec retour ressort doux.
struct AccentButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(Term.onAccent)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(enabled ? Term.accent : Term.muted.opacity(0.32))
            )
            .scaleEffect(configuration.isPressed && enabled ? 0.97 : 1)
            .opacity(configuration.isPressed && enabled ? 0.92 : 1)
            .animation(Motion.crisp, value: configuration.isPressed)
    }
}

/// Couleur d'accent choisie dans les réglages (indigo éditorial par défaut).
enum AccentChoice: String, CaseIterable, Identifiable {
    case blue, green, red, yellow, purple, pink, white, black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blue:   return "Indigo"
        case .green:  return "Sauge"
        case .red:    return "Terracotta"
        case .yellow: return "Ambre"
        case .purple: return "Prune"
        case .pink:   return "Rose poudré"
        case .white:  return "Ivoire"
        case .black:  return "Encre"
        }
    }

    var color: Color {
        switch self {
        case .blue:   return Color(red: 0.239, green: 0.353, blue: 0.502) // #3D5A80 indigo doux
        case .green:  return Color(red: 0.255, green: 0.525, blue: 0.405) // #418667 vert sauge
        case .red:    return Color(red: 0.720, green: 0.335, blue: 0.275) // terracotta
        case .yellow: return Color(red: 0.790, green: 0.590, blue: 0.210) // ambre doux
        case .purple: return Color(red: 0.435, green: 0.365, blue: 0.560) // prune
        case .pink:   return Color(red: 0.725, green: 0.430, blue: 0.495) // rose poudré
        case .white:  return Color(red: 0.890, green: 0.880, blue: 0.855) // ivoire
        case .black:  return Color(red: 0.145, green: 0.160, blue: 0.195) // encre
        }
    }

    static var current: AccentChoice {
        AccentChoice(rawValue: UserDefaults.standard.string(forKey: AppSettings.accentKey) ?? "") ?? .blue
    }
}

extension View {
    func headerIconChip() -> some View {
        self
            .frame(width: 36, height: 36)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Term.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Term.border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    func squareChip(_ size: CGFloat = 36) -> some View {
        self
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Term.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Term.border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
