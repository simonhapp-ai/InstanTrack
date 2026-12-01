import AVFoundation
import Foundation
import Observation
import Speech

/// On-device speech → text for the voice onboarding (de-DE).
///
/// Privacy: audio never leaves the device. Recognition runs on the device whenever the
/// recognizer supports it (`requiresOnDeviceRecognition`); only the final text (≤ 500
/// characters) is used afterwards. Audio/recognition callbacks arrive on background threads,
/// so they are built in `nonisolated` helpers and hop to the main actor with plain values.
@MainActor
@Observable
final class SpeechOnboardingService {
    enum State: Equatable {
        case idle, requesting, listening, finished
        /// Microphone or speech permission was declined → offer typing instead.
        case denied
        case unavailable(String)
    }

    static let maxCharacters = 500

    private(set) var state: State = .idle
    private(set) var transcript = ""
    /// Recent input levels 0…1 for the waveform (newest last).
    private(set) var levels: [Double] = Array(repeating: 0, count: 28)
    private(set) var isOnDevice = false

    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?

    var isListening: Bool { state == .listening }

    func start() async {
        guard state != .listening else { return }
        state = .requesting
        let speech = await Self.requestSpeechAuthorization()
        guard speech == .authorized else { state = .denied; return }
        guard await AVAudioApplication.requestRecordPermission() else { state = .denied; return }
        guard let recognizer, recognizer.isAvailable else {
            state = .unavailable("Die Spracherkennung ist gerade nicht verfügbar.")
            return
        }
        do {
            try begin(with: recognizer)
            state = .listening
        } catch {
            stopAudio()
            state = .unavailable("Das Mikrofon konnte nicht gestartet werden.")
        }
    }

    /// Stops listening and keeps the text recognised so far.
    func stop() {
        request?.endAudio()
        stopAudio()
        if state == .listening || state == .requesting { state = .finished }
    }

    func reset() {
        stop()
        transcript = ""
        levels = Array(repeating: 0, count: levels.count)
        state = .idle
    }

    /// The text that may leave the app: trimmed and capped at 500 characters.
    var finalText: String {
        String(transcript.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxCharacters))
    }

    // MARK: Audio + recognition

    private func begin(with recognizer: SFSpeechRecognizer) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        isOnDevice = recognizer.supportsOnDeviceRecognition
        if isOnDevice { request.requiresOnDeviceRecognition = true }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.makeTap(request: request) { [weak self] level in
                             Task { @MainActor in self?.push(level: level) }
                         })
        engine.prepare()
        try engine.start()

        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler { [weak self] text, isFinal in
            Task { @MainActor in self?.receive(text: text, isFinal: isFinal) }
        })
        self.engine = engine
        self.request = request
    }

    private func push(level: Double) {
        levels.removeFirst()
        levels.append(level)
    }

    private func receive(text: String?, isFinal: Bool) {
        if let text { transcript = String(text.prefix(Self.maxCharacters)) }
        if isFinal { stop() }
    }

    private func stopAudio() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        task?.cancel()
        task = nil
        request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Background callbacks (never main-actor isolated)

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    /// Audio tap: feeds the recogniser and reports a smoothed RMS level (0…1).
    nonisolated private static func makeTap(
        request: SFSpeechAudioBufferRecognitionRequest,
        onLevel: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            var sum: Float = 0
            for index in 0..<count { sum += samples[index] * samples[index] }
            let rms = sqrt(sum / Float(count))
            // ~ -50 dB … -10 dB → 0 … 1
            let db = 20 * log10(max(rms, 0.000_01))
            onLevel(Double(min(1, max(0, (db + 50) / 40))))
        }
    }

    nonisolated private static func makeResultHandler(
        onText: @escaping @Sendable (String?, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            onText(result?.bestTranscription.formattedString, (result?.isFinal ?? false) || error != nil)
        }
    }
}
