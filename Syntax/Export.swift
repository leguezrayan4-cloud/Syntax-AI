import SwiftUI
import UIKit
import CoreText

/// Génère un PDF propre de la conversation (plusieurs pages si besoin).
enum ConversationPDF {
    static func make(title: String, messages: [Message]) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)   // format A4 en points
        let margin: CGFloat = 48

        let body = NSMutableAttributedString()
        body.append(NSAttributedString(string: title + "\n\n",
                                       attributes: [.font: UIFont.boldSystemFont(ofSize: 20)]))
        for m in messages where !m.text.isEmpty {
            let label = m.role == "user" ? "TOI" : "SYNTAX"
            body.append(NSAttributedString(string: label + "\n",
                                           attributes: [.font: UIFont.boldSystemFont(ofSize: 10),
                                                        .foregroundColor: UIColor.darkGray]))
            body.append(NSAttributedString(string: m.text + "\n\n",
                                           attributes: [.font: UIFont.systemFont(ofSize: 12.5),
                                                        .foregroundColor: UIColor.black]))
        }

        let safeName = String(title.replacingOccurrences(of: "/", with: "-").prefix(60))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            (safeName.isEmpty ? "conversation" : safeName) + ".pdf")

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        do {
            try renderer.writePDF(to: url) { ctx in
                let framesetter = CTFramesetterCreateWithAttributedString(body as CFAttributedString)
                let textRect = pageRect.insetBy(dx: margin, dy: margin)
                var start = 0
                repeat {
                    ctx.beginPage()
                    let cg = ctx.cgContext
                    cg.saveGState()
                    // CoreText dessine de bas en haut : on retourne le repère pour un texte droit.
                    cg.translateBy(x: 0, y: pageRect.height)
                    cg.scaleBy(x: 1, y: -1)
                    let path = CGPath(rect: textRect, transform: nil)
                    let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: start, length: 0), path, nil)
                    CTFrameDraw(frame, cg)
                    cg.restoreGState()
                    let visible = CTFrameGetVisibleStringRange(frame).length
                    if visible <= 0 { break }
                    start += visible
                } while start < body.length
            }
            return url
        } catch {
            return nil
        }
    }
}

/// Feuille de partage iOS (enregistrer, AirDrop, Fichiers…).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
