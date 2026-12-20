import SwiftUI
import AVKit

/// Visionneuse plein écran d'une image ou d'une vidéo jointe.
/// Glisser vers le bas ferme la visionneuse (le contenu suit le doigt, puis s'en va).
struct MediaViewer: View {
    let file: PendingFile
    @Environment(\.dismiss) private var dismiss

    @State private var drag: CGSize = .zero
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var player: AVPlayer?

    private var dragProgress: Double { min(1, Double(abs(drag.height)) / 300) }

    var body: some View {
        ZStack {
            Color.black
                .opacity(1 - dragProgress * 0.7)
                .ignoresSafeArea()

            content
                .offset(y: drag.height)
                .scaleEffect(1 - CGFloat(dragProgress) * 0.12)
                .gesture(dismissDrag)

            VStack {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.white.opacity(0.18)))
                    }
                    .accessibilityLabel("Fermer")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                Spacer()
                Text(file.name)
                    .font(Term.mono(12))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.bottom, 12)
            }
            .opacity(1 - dragProgress)
        }
        .onAppear {
            if file.kind == .video, let url = file.videoURL {
                let p = AVPlayer(url: url)
                player = p
                p.play()
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    @ViewBuilder
    private var content: some View {
        if file.kind == .video, let player {
            VideoPlayer(player: player)
                .ignoresSafeArea(edges: .bottom)
        } else if let image = file.image ?? file.thumbnail {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(zoom)
                .gesture(
                    MagnificationGesture()
                        .onChanged { zoom = max(1, min(5, baseZoom * $0)) }
                        .onEnded { _ in
                            baseZoom = zoom
                            if zoom < 1.05 {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { zoom = 1; baseZoom = 1 }
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        zoom = zoom > 1 ? 1 : 2.5
                        baseZoom = zoom
                    }
                }
        }
    }

    /// Glissement vers le bas : suit le doigt, ferme au-delà d'un seuil, sinon revient.
    /// Désactivé quand l'image est zoomée (le doigt sert alors à explorer).
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard zoom <= 1.05 else { return }
                if value.translation.height > 0 || drag.height > 0 {
                    drag = CGSize(width: 0, height: max(0, value.translation.height))
                }
            }
            .onEnded { value in
                guard zoom <= 1.05 else { return }
                if value.translation.height > 120 || value.predictedEndTranslation.height > 350 {
                    withAnimation(.easeIn(duration: 0.22)) { drag = CGSize(width: 0, height: 700) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { dismiss() }
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { drag = .zero }
                }
            }
    }
}
