import AVFoundation
import Foundation
import Observation
import Speech

/// On-device speech → text for "Sprechen" on the capture screen (de-DE).
/// The microphone only stops by hand; long pauses that end a recognition request continue seamlessly.
/// Privacy: audio never leaves the device and is never stored; recognition runs on the device when supported.
@MainActor
@Observable
final class SpeechTranscriber {
    enum State: Equatable {
        case idle, requesting, listening, paused, finished
        case denied
        case unavailable(String)
    }

    static let maxCharacters = 3_000

    /// Words the German recogniser should keep as said (brands, English food words).
    static let vocabulary: [String] = ["Skyr", "Whey", "Proteinshake", "Porridge", "Overnight Oats", "Bowl", "Poke Bowl", "Wrap",
                                       "Burger", "Cheeseburger", "Nuggets", "Latte Macchiato", "Flat White", "Cappuccino",
                                       "Cola Zero", "Pepsi Max", "Red Bull", "Haribo", "Nutella", "Granola", "Hummus", "Tofu",
                                       "Smoothie", "Bagel", "Toast", "Döner", "Dürüm", "Sushi", "Ramen", "Pad Thai", "Curry"]

    /// Microphone + speech recognition together – asked once on a screen that explains why.
    enum Permission: Equatable { case notDetermined, granted, denied }

    private(set) var state: State = .idle
    private(set) var permission: Permission = SpeechTranscriber.currentPermission()
    /// The answer to the current question so far.
    private(set) var transcript = ""
    /// When the last words arrived (or the question changed) – drives the "nudge" after silence.
    private(set) var lastActivity = Date()
    /// Recent input levels 0…1 for the waveform (newest last).
    private(set) var levels: [Double] = Array(repeating: 0, count: 28)
    private(set) var isOnDevice = false

    @ObservationIgnored private lazy var recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    /// Switching the audio session on and off can take a second – never on the main thread, always in order.
    nonisolated private static let audioQueue = DispatchQueue(label: "instantrack.audio-session", qos: .userInitiated)
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private let requests = RequestBox()
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    /// Text of earlier requests within the current answer (after a recognition restart).
    @ObservationIgnored private var committed = ""
    /// Results of an older request are ignored.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var recentRestarts: [Date] = []

    var isListening: Bool { state == .listening }

    static func currentPermission() -> Permission {
        let speech = SFSpeechRecognizer.authorizationStatus()
        let microphone = AVAudioApplication.shared.recordPermission
        if speech == .denied || speech == .restricted || microphone == .denied { return .denied }
        if speech == .authorized && microphone == .granted { return .granted }
        return .notDetermined
    }

    /// Asks for speech recognition, then the microphone (system dialogs). Nothing is recorded yet.
    @discardableResult
    func requestPermissions() async -> Bool {
        let speech = await Self.requestSpeechAuthorization()
        let microphone = speech == .authorized ? await AVAudioApplication.requestRecordPermission() : false
        permission = speech == .authorized && microphone ? .granted : .denied
        if permission == .denied { state = .denied }
        return permission == .granted
    }

    /// Starts (or resumes) listening; the current answer continues.
    func start() async {
        guard state != .listening, state != .requesting else { return }
        state = .requesting
        guard await requestPermissions() else { state = .denied; return }
        guard let recognizer, recognizer.isAvailable else {
            state = .unavailable("Die Spracherkennung ist gerade nicht verfügbar.")
            return
        }
        do {
            committed = transcript
            try await Self.activateAudioSession()
            // Left the screen or stopped while the session was starting.
            guard state == .requesting else { Self.deactivateAudioSession(); return }
            try startAudio()
            startRecognition(with: recognizer)
            state = .listening
            lastActivity = .now
        } catch {
            stopAudio()
            Self.deactivateAudioSession()
            state = .unavailable("Das Mikrofon konnte nicht gestartet werden.")
        }
    }

    /// Pauses the microphone; the answer so far is kept.
    func pause() {
        guard state == .listening else { return }
        stopAudio()
        state = .paused
    }

    /// Closes the current answer and starts the next one (the microphone keeps running).
    @discardableResult
    func nextSegment() -> String {
        let answer = String(transcript.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxCharacters))
        committed = ""
        transcript = ""
        lastActivity = .now
        if state == .listening, let recognizer {
            requests.end()
            task?.cancel()
            startRecognition(with: recognizer)
        }
        return answer
    }

    /// Stops listening and keeps the text recognised so far.
    func stop() {
        requests.end()
        stopAudio()
        if state == .listening || state == .requesting || state == .paused { state = .finished }
    }

    func reset() {
        stop()
        transcript = ""
        committed = ""
        levels = Array(repeating: 0, count: levels.count)
        state = .idle
    }

    #if DEBUG
    /// Screenshots: a recognised answer without speaking.
    func preview(transcript: String) {
        permission = .granted
        state = .paused
        self.transcript = transcript
        levels = (0..<levels.count).map { 0.25 + 0.5 * abs(sin(Double($0) / 2.5)) }
    }
    #endif

    // MARK: Audio + recognition

    private func startAudio() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // No usable input (no microphone, a call, a broken route): installTap would raise an
        // Objective-C exception and kill the app – fail softly instead.
        guard format.sampleRate > 0, format.channelCount > 0 else { throw SpeechAudioError.noInput }
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.makeTap(requests: requests) { [weak self] level in
                             Task { @MainActor in self?.push(level: level) }
                         })
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    private func startRecognition(with recognizer: SFSpeechRecognizer) {
        generation += 1
        let current = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.contextualStrings = Self.vocabulary
        isOnDevice = recognizer.supportsOnDeviceRecognition
        if isOnDevice { request.requiresOnDeviceRecognition = true }
        requests.set(request)
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler { [weak self] text, isFinal in
            Task { @MainActor in self?.receive(text: text, isFinal: isFinal, generation: current) }
        })
    }

    private func push(level: Double) {
        levels.removeFirst()
        levels.append(level)
    }

    private func receive(text: String?, isFinal: Bool, generation: Int) {
        guard generation == self.generation else { return }
        if let text, !text.isEmpty {
            let joined = committed.isEmpty ? text : committed + " " + text
            if joined != transcript {
                transcript = String(joined.prefix(Self.maxCharacters))
                lastActivity = .now
            }
        }
        // A request ended (time limit, long pause, error): keep listening with a new one.
        guard isFinal, state == .listening, let recognizer else { return }
        committed = transcript
        recentRestarts = recentRestarts.filter { $0.timeIntervalSinceNow > -3 } + [.now]
        if recentRestarts.count > 5 {
            stop()
            state = .unavailable("Die Spracherkennung hat gerade Probleme. Schreib dein Essen einfach in die Suche.")
            return
        }
        startRecognition(with: recognizer)
    }

    nonisolated private static func activateAudioSession() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            audioQueue.async {
                continuation.resume(with: Result {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                    try session.setActive(true, options: .notifyOthersOnDeactivation)
                })
            }
        }
    }

    nonisolated private static func deactivateAudioSession() {
        audioQueue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    /// Does nothing when the microphone is not running – `stop()` is called on every mode and tab change.
    private func stopAudio() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        generation += 1
        task?.cancel()
        task = nil
        requests.set(nil)
        Self.deactivateAudioSession()
    }

    // MARK: Background callbacks (never main-actor isolated)

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    /// Audio tap: feeds the current recognition request and reports a smoothed RMS level (0…1).
    nonisolated private static func makeTap(
        requests: RequestBox,
        onLevel: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            requests.append(buffer)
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

/// The recognition request the audio tap feeds – swapped per answer while the audio keeps running.
nonisolated final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.withLock { self.request = request }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock { request }?.append(buffer)
    }

    func end() {
        lock.withLock { request }?.endAudio()
    }
}

enum SpeechAudioError: Error { case noInput }
