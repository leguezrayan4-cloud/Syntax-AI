import AVFoundation
import NaturalLanguage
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

/// Lecture à voix haute des réponses :
/// 1) Essaie d'abord la voix IA unique du serveur (`POST /api/tts`) jouée via AVAudioPlayer.
/// 2) Si le serveur n'est pas configuré ou est hors ligne, bascule automatiquement sur
///    AVSpeechSynthesizer avec détection automatique de la langue par paragraphe (NLLanguageRecognizer).
final class SpeechOutput: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @Published var speakingID: UUID?
    @Published var paused = false

    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var remoteTask: Task<Void, Never>?
    private var activeRunID = 0
    private var utteranceQueue: [AVSpeechUtterance] = []
    private var currentUtterance: AVSpeechUtterance?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, id: UUID) {
        let cleaned = SpeechText.clean(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !cleaned.isEmpty else { return }

        stop()
        activeRunID += 1
        let runID = activeRunID

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)

        speakingID = id
        paused = false

        let payload = String(cleaned.prefix(4000))
        let mode = UserDefaults.standard.string(forKey: "voiceMode") ?? "auto"
        if mode == "native" {
            speakNativeMultilingual(payload)
            return
        }
        remoteTask = Task { [weak self] in
            guard let self else { return }
            if let audioData = await self.fetchRemoteTTS(text: payload) {
                await MainActor.run {
                    guard self.activeRunID == runID else { return }
                    self.playAudioData(audioData, fallbackText: payload, runID: runID)
                }
            } else {
                await MainActor.run {
                    guard self.activeRunID == runID else { return }
                    self.speakNativeMultilingual(payload)
                }
            }
        }
    }

    func togglePause() {
        if let player {
            if player.isPlaying {
                player.pause()
                paused = true
            } else {
                player.play()
                paused = false
            }
            return
        }
        if synth.isPaused {
            synth.continueSpeaking()
            paused = false
        } else if synth.isSpeaking {
            synth.pauseSpeaking(at: .word)
            paused = true
        }
    }

    func stop() {
        activeRunID += 1
        remoteTask?.cancel()
        remoteTask = nil

        player?.stop()
        player = nil

        currentUtterance = nil
        utteranceQueue.removeAll()
        synth.stopSpeaking(at: .immediate)

        speakingID = nil
        paused = false
    }

    // MARK: - Remote neural TTS (POST /api/tts)

    private func fetchRemoteTTS(text: String) async -> Data? {
        guard let req = try? API.request(
            "POST",
            "/api/tts",
            body: ["text": text, "speed": SpeechSpeed.current.rawValue],
            timeout: 25
        ) else {
            return nil
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let contentType = http.value(forHTTPHeaderField: "Content-Type"),
                  contentType.lowercased().contains("audio"),
                  !data.isEmpty else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    private func playAudioData(_ data: Data, fallbackText: String, runID: Int) {
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.prepareToPlay()
            player = p
            p.play()
        } catch {
            guard activeRunID == runID else { return }
            speakNativeMultilingual(fallbackText)
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            guard player === self.player else { return }
            self.player = nil
            self.speakingID = nil
            self.paused = false
        }
    }

    // MARK: - Native fallback with automatic language detection

    private func speakNativeMultilingual(_ text: String) {
        let paragraphs = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let chunks = paragraphs.isEmpty ? [text] : paragraphs
        let fallbackLang = detectLanguageCode(for: text) ?? "fr"

        utteranceQueue = chunks.map { chunk in
            let lang = detectLanguageCode(for: chunk) ?? fallbackLang
            let u = AVSpeechUtterance(string: chunk)
            u.voice = bestVoice(for: lang)
            u.rate = SpeechSpeed.current.rate
            u.postUtteranceDelay = 0.08
            return u
        }

        speakNextUtterance()
    }

    private func speakNextUtterance() {
        guard !utteranceQueue.isEmpty else {
            currentUtterance = nil
            speakingID = nil
            paused = false
            return
        }
        let next = utteranceQueue.removeFirst()
        currentUtterance = next
        synth.speak(next)
    }

    private func detectLanguageCode(for text: String) -> String? {
        guard text.count >= 8 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage,
              dominant != .undetermined else {
            return nil
        }
        let hypotheses = recognizer.languageHypotheses(withMaximum: 1)
        if let confidence = hypotheses[dominant], confidence < 0.35 {
            return nil
        }
        return dominant.rawValue
    }

    /// Meilleure voix installée sur l'iPhone pour une langue donnée (Premium > Améliorée > standard).
    private func bestVoice(for languageCode: String) -> AVSpeechSynthesisVoice? {
        let prefix = languageCode.lowercased().prefix(2)
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix(prefix)
        }
        if let best = voices.max(by: { $0.quality.rawValue < $1.quality.rawValue }) {
            return best
        }
        return AVSpeechSynthesisVoice(language: languageCode)
            ?? AVSpeechSynthesisVoice(language: "fr-FR")
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.speakNextUtterance()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.currentUtterance else { return }
            self.currentUtterance = nil
            self.utteranceQueue.removeAll()
            self.speakingID = nil
            self.paused = false
        }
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
