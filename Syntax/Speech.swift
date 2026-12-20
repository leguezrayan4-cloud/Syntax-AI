import AVFoundation
import Speech
import SwiftUI

/// Dictée vocale (Speech framework) avec niveaux sonores pour la forme d'onde.
/// Reprise complète du système de l'ancienne version de Syntax.
@MainActor
final class SpeechService: ObservableObject {
    static let shared = SpeechService()

    @Published private(set) var isRecording = false
    @Published var transcript = ""
    @Published var errorText: String?
    /// Niveaux sonores récents (0...1) pour la forme d'onde.
    @Published private(set) var levels: [CGFloat] = []

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var starting = false
    private var sessionActive = false
    private var runID = 0

    private init() {}

    func toggle() {
        if isRecording {
            stop()
        } else {
            Task { await start() }
        }
    }

    func start() async {
        guard !isRecording, !starting else { return }
        starting = true
        defer { starting = false }
        runID += 1
        let currentRun = runID
        errorText = nil
        transcript = ""
        levels = []

        let speechStatus: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            errorText = "Autorise la reconnaissance vocale dans Réglages > Syntax."
            return
        }
        guard runID == currentRun else { return }

        let micGranted: Bool = await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        guard micGranted else {
            errorText = "Autorise le micro dans Réglages > Syntax."
            return
        }
        guard runID == currentRun else { return }

        guard let recognizer, recognizer.isAvailable else {
            errorText = "Reconnaissance vocale indisponible."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            sessionActive = true

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.request = request

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
                let level = syntaxAudioLevel(buffer)
                Task { @MainActor in SpeechService.shared.pushLevel(level) }
            }
            tapInstalled = true

            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true
            Haptics.play(.navigation)

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self, self.runID == currentRun else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if result?.isFinal == true || (error != nil && result != nil) {
                        // Laisse SwiftUI appliquer la transcription finale avant de passer isRecording à false.
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 120_000_000)
                            guard let self, self.runID == currentRun, self.isRecording else { return }
                            self.stop()
                        }
                    } else if error != nil {
                        self.stop()
                    }
                }
            }
        } catch {
            errorText = "Impossible de démarrer la dictée."
            stop()
        }
    }

    func stop() {
        // Invalide aussi un démarrage encore en attente d'autorisation ou un callback tardif.
        runID += 1
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        let wasActive = sessionActive
        sessionActive = false
        isRecording = false
        if wasActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func pushLevel(_ value: CGFloat) {
        levels.append(value)
        if levels.count > 120 { levels.removeFirst(levels.count - 120) }
    }

    func resetTranscript() {
        transcript = ""
    }
}

/// Niveau sonore (RMS) d'un buffer audio, ramené entre 0 et 1.
func syntaxAudioLevel(_ buffer: AVAudioPCMBuffer) -> CGFloat {
    guard let data = buffer.floatChannelData?[0] else { return 0 }
    let n = Int(buffer.frameLength)
    guard n > 0 else { return 0 }
    var sum: Float = 0
    for i in 0..<n { sum += data[i] * data[i] }
    let rms = (sum / Float(n)).squareRoot()
    return CGFloat(min(1, rms * 6))
}

/// Affiche le niveau sonore capté pendant la dictée (points + barres), comme
/// une piste audio qui défile de gauche à droite.
struct DictationWaveform: View {
    let levels: [CGFloat]

    var body: some View {
        Canvas { context, size in
            let count = 48
            let step = size.width / CGFloat(count)
            let midY = size.height / 2

            for i in 0..<count {
                let x = step * (CGFloat(i) + 0.5)
                let dot = Path(ellipseIn: CGRect(x: x - 1, y: midY - 1, width: 2, height: 2))
                context.fill(dot, with: .color(Term.muted.opacity(0.55)))
            }

            let recent = Array(levels.suffix(count))
            let offset = count - recent.count
            for (index, level) in recent.enumerated() {
                let x = step * (CGFloat(offset + index) + 0.5)
                let height = max(4, level * size.height)
                let bar = Path(roundedRect: CGRect(x: x - 1.5, y: midY - height / 2, width: 3, height: height),
                               cornerRadius: 1.5)
                context.fill(bar, with: .color(Term.accent))
            }
        }
        .frame(height: 28)
    }
}

/// Lecture à voix haute des réponses : pause, reprise et arrêt, avec la meilleure voix française.
final class SpeechOutput: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var speakingID: UUID?
    @Published var paused = false

    private let synth = AVSpeechSynthesizer()
    private var currentUtterance: AVSpeechUtterance?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, id: UUID) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        stop()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: String(SpeechText.clean(clean).prefix(4000)))
        utterance.voice = bestFrenchVoice()
        utterance.rate = SpeechSpeed.current.rate
        currentUtterance = utterance
        speakingID = id
        paused = false
        synth.speak(utterance)
    }

    func togglePause() {
        if synth.isPaused {
            synth.continueSpeaking()
            paused = false
        } else if synth.isSpeaking {
            synth.pauseSpeaking(at: .word)
            paused = true
        }
    }

    func stop() {
        currentUtterance = nil
        synth.stopSpeaking(at: .immediate)
        speakingID = nil
        paused = false
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.currentUtterance = nil
            self.speakingID = nil
            self.paused = false
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.currentUtterance = nil
            self.speakingID = nil
            self.paused = false
        }
    }

    /// La voix française la plus qualitative installée sur l'iPhone (Améliorée > Premium > standard).
    private func bestFrenchVoice() -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("fr") }
        let frFR = all.filter { $0.language == "fr-FR" }
        let candidates = frFR.isEmpty ? all : frFR
        return candidates.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "fr-FR")
    }
}


/// Prépare un texte pour la lecture : ni emojis, ni symboles markdown, ni blocs de code, ni liens.
enum SpeechText {
    static func clean(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: "```[\\s\\S]*?```", with: " (bloc de code omis) ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: "https?://\\S+", with: " lien ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?m)^\\s*([-+•]|\\d+\\.)\\s+", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "[*_`#>|~]", with: "", options: .regularExpression)
        let scalars = s.unicodeScalars.filter { !isEmojiLike($0) }
        s = String(String.UnicodeScalarView(scalars))
        s = s.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isEmojiLike(_ u: Unicode.Scalar) -> Bool {
        if u.properties.isEmojiPresentation { return true }
        if u.value > 0xFF && u.properties.isEmoji { return true }
        if (0x2600...0x27BF).contains(u.value) || (0x1F300...0x1FAFF).contains(u.value) { return true }
        return u.value == 0xFE0F || u.value == 0x200D
    }
}
