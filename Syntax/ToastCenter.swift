import SwiftUI

enum ToastKind: Equatable {
    case success, error, info

    var color: Color {
        switch self {
        case .success: return .green
        case .error: return .red
        case .info: return .orange
        }
    }

    var icon: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
}

struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    let kind: ToastKind
    let message: String
    let duration: Double
}

/// Notifications temporaires affichées en haut à droite. Activation et durée
/// (1 à 10 secondes) réglables dans Réglages > Accessibilité.
@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()
    @Published private(set) var current: ToastItem?

    private init() {}

    static let enabledKey = "toastsEnabled"
    static let durationKey = "toastDuration"
    static let minDuration: Double = 1
    static let maxDuration: Double = 10

    // Tâche d'auto-disparition du toast affiché. On la garde pour pouvoir l'annuler
    // explicitement : sans ça, un ancien minuteur pouvait, dans certains enchaînements
    // (plusieurs toasts coup sur coup, app repassée en arrière-plan pendant l'attente),
    // ne jamais se déclencher correctement et laisser le message affiché pour de bon.
    private var dismissTask: Task<Void, Never>?

    private var configuredDuration: Double {
        let defaults = UserDefaults.standard
        let stored = defaults.object(forKey: Self.durationKey) == nil ? 3 : defaults.double(forKey: Self.durationKey)
        return min(max(stored, Self.minDuration), Self.maxDuration)
    }

    private var isEnabled: Bool {
        (UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool) ?? true
    }

    func show(_ kind: ToastKind, _ message: String) {
        // On annule systématiquement tout minuteur en attente avant d'en reprogrammer un :
        // il ne peut jamais y avoir plus d'une tâche de disparition active à la fois.
        dismissTask?.cancel()
        dismissTask = nil
        guard isEnabled else { return }
        let item = ToastItem(kind: kind, message: message, duration: configuredDuration)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            current = item
        }
        let id = item.id
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(item.duration * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            if self.current?.id == id {
                withAnimation(.easeInOut(duration: 0.25)) { self.current = nil }
            }
            self.dismissTask = nil
        }
    }

    /// Fait disparaître le toast affiché immédiatement (ex. bouton "fermer" explicite).
    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        withAnimation(.easeInOut(duration: 0.25)) { current = nil }
    }
}

struct ToastOverlay: View {
    @ObservedObject var center = ToastCenter.shared
    @State private var progress: CGFloat = 1

    var body: some View {
        VStack {
            if let toast = center.current {
                HStack(spacing: 10) {
                    Image(systemName: toast.kind.icon)
                        .foregroundStyle(toast.kind.color)
                    Text(toast.message)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.black.opacity(0.86))
                )
                .overlay(alignment: .bottom) {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(toast.kind.color)
                            .frame(width: proxy.size.width * progress, height: 3)
                    }
                    .frame(height: 3)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .offset(y: 2)
                }
                .padding(.trailing, 16)
                .padding(.top, 8)
                .frame(maxWidth: 320, alignment: .trailing)
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .onAppear {
                    progress = 1
                    withAnimation(.linear(duration: toast.duration)) {
                        progress = 0
                    }
                }
                .id(toast.id)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .allowsHitTesting(false)
    }
}
