@preconcurrency import AVFoundation
import Foundation
import Observation
import Speech
import InstanTrackKit

/// Speech → text for "Sprechen" (de-DE). Records exactly from `start()` to `finish()`; pauses never end or shorten it:
/// iOS 26 uses Apple's dictation engine (`DictationSession`), older systems `SFSpeechRecognizer`, whose restarts after a
/// pause are put back together by `TranscriptAssembler`.
/// Privacy: audio is never stored; recognition runs on the device when supported.
@MainActor
@Observable
final class SpeechTranscriber {
    enum State: Equatable {
        case idle, requesting, listening
        /// Released: the last words are still being written.
        case finishing
        case finished
        case denied
        case unavailable(String)
    }

    static let maxCharacters = 6_000
    private static let language = Locale(identifier: "de-DE")

    /// Words the German recogniser should keep as said (brands, English food words).
    static let vocabulary: [String] = ["Skyr", "Whey", "Proteinshake", "Porridge", "Overnight Oats", "Bowl", "Poke Bowl", "Wrap",
                                       "Burger", "Cheeseburger", "Nuggets", "Latte Macchiato", "Flat White", "Cappuccino",
                                       "Cola Zero", "Pepsi Max", "Red Bull", "Haribo", "Nutella", "Granola", "Hummus", "Tofu",
                                       "Smoothie", "Bagel", "Toast", "Döner", "Dürüm", "Sushi", "Ramen", "Pad Thai", "Curry"]

    /// Microphone + speech recognition together – asked once on a screen that explains why.
    enum Permission: Equatable { case notDetermined, granted, denied }

    private(set) var state: State = .idle
    private(set) var permission: Permission = SpeechTranscriber.currentPermission()
    /// Everything said since the last `reset()`.
    private(set) var transcript = ""
    /// Recent input levels 0…1 for the waveform (newest last).
    private(set) var levels: [Double] = Array(repeating: 0, count: 40)
    /// When the microphone really started – drives the running time.
    private(set) var startedAt: Date?

    @ObservationIgnored private lazy var recognizer = SFSpeechRecognizer(locale: Self.language)
    /// Switching the audio session on and off can take a second – never on the main thread, always in order.
    nonisolated private static let audioQueue = DispatchQueue(label: "instantrack.audio-session", qos: .userInitiated)
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private let feed = AudioFeed()
    @ObservationIgnored private var assembler = TranscriptAssembler()
    /// `DictationSession` (iOS 26) – `Any` because stored properties cannot be limited to a system version.
    @ObservationIgnored private var dictation: AnyObject?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    /// Results of an older recognition are ignored.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var requestEnded = false
    /// Some iPhones promise recognition on the device and then cannot start it: go on with Apple's server.
    @ObservationIgnored private var deviceFailed = false
    @ObservationIgnored private var heardSomething = false
    @ObservationIgnored private var lastResult = Date.distantPast
    @ObservationIgnored private var recentRestarts: [Date] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    #if DEBUG
    /// Plays a file instead of the microphone (`-speechFile <path>`) and acts like the iPhone's recogniser at its worst
    /// (`actAsRecognizer`) – Apple's own does not run reliably in the simulator.
    @ObservationIgnored private var playback: Task<Void, Never>?
    private static var testFile: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-speechFile"), index + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[index + 1])
    }
    #endif

    var isListening: Bool { state == .listening }
    /// Pressed, but the microphone is not there yet – or released and still writing.
    var isBusy: Bool { state == .requesting || state == .finishing }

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
        #if DEBUG
        if Self.testFile != nil { permission = await Self.requestSpeechAuthorization() == .authorized ? .granted : .denied; return permission == .granted }
        #endif
        let speech = await Self.requestSpeechAuthorization()
        let microphone = speech == .authorized ? await AVAudioApplication.requestRecordPermission() : false
        permission = speech == .authorized && microphone ? .granted : .denied
        if permission == .denied { state = .denied }
        return permission == .granted
    }

    /// Starts recording; text that is already there continues. `state` is `.listening` once the microphone really runs.
    func start() async {
        guard state != .listening, !isBusy else { return }
        state = .requesting
        guard await requestPermissions() else { state = .denied; return }
        guard state == .requesting else { return }
        do {
            try await Self.activateAudioSession()
            // Released or left the screen while the session was starting.
            guard state == .requesting else { Self.deactivateAudioSession(); return }
            // The microphone first: what is said while the recogniser starts waits in the feed.
            try startAudio()
            levels = Array(repeating: 0, count: levels.count)
            startedAt = .now
            state = .listening
        } catch {
            stopAudio()
            state = .unavailable("Das Mikrofon konnte nicht gestartet werden.")
            return
        }
        await startRecognition()
    }

    /// Released: records the last syllable, waits for the last words and returns everything that was said.
    @discardableResult
    func finish() async -> String {
        guard state == .listening else { stop(); return transcript }
        state = .finishing
        try? await Task.sleep(for: .milliseconds(250))
        guard state == .finishing else { return transcript }
        stopMicrophone()
        // The recogniser may still be starting (a short word) – its audio is waiting in the feed.
        await wait(upTo: .seconds(2)) { self.dictation != nil || self.request != nil }
        if #available(iOS 26.0, *), let session = dictation as? DictationSession {
            feed.hold()
            var isWritten = false
            Task { await session.finish(); isWritten = true }
            await wait(upTo: .seconds(4)) { isWritten }
        } else {
            request?.endAudio()
            await wait(upTo: .seconds(3)) { self.requestEnded }
        }
        guard state == .finishing else { return transcript }
        stop()
        return transcript
    }

    /// Stops at once and keeps the text recognised so far (leaving the screen).
    func stop() {
        stopAudio()
        assembler.closePart()
        startedAt = nil
        if state == .listening || isBusy { state = .finished }
    }

    func reset() {
        stop()
        transcript = ""
        assembler = TranscriptAssembler()
        levels = Array(repeating: 0, count: levels.count)
        state = .idle
    }

    #if DEBUG
    /// Screenshots: speaking without a microphone.
    func preview(transcript: String, listening: Bool) {
        permission = .granted
        state = listening ? .listening : .idle
        startedAt = listening ? Date.now.addingTimeInterval(-14) : nil
        self.transcript = transcript
        levels = (0..<levels.count).map { 0.2 + 0.6 * abs(sin(Double($0) / 2.3) * cos(Double($0) / 5)) }
    }
    #endif

    private func wait(upTo limit: Duration, until done: () -> Bool) async {
        let deadline = ContinuousClock.now + limit
        while !done(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(40)) }
    }

    // MARK: Audio

    private func startAudio() throws {
        #if DEBUG
        if let url = Self.testFile { return playBack(url) }
        #endif
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // No usable input (no microphone, a call, a broken route): installTap would raise an
        // Objective-C exception and kill the app – fail softly instead.
        guard format.sampleRate > 0, format.channelCount > 0 else { throw SpeechAudioError.noInput }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: makeTap())
        engine.prepare()
        try engine.start()
        self.engine = engine
        observeInterruptions(of: engine)
    }

    private func makeTap() -> AVAudioNodeTapBlock {
        Self.makeTap(feed: feed) { [weak self] level in Task { @MainActor in self?.push(level: level) } }
    }

    /// Headphones in or out stop the engine silently, a call takes the microphone away – neither may lose what was said.
    private func observeInterruptions(of engine: AVAudioEngine) {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.restartMicrophone() }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let began = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
                if began { Task { @MainActor in await self?.finish() } }
            },
        ]
    }

    private func restartMicrophone() {
        guard state == .listening else { return }
        stopMicrophone()
        do { try startAudio() } catch { Task { await finish() } }
        // The old recogniser takes only one audio format per request.
        if request != nil { restartRequest() }
    }

    private func stopMicrophone() {
        #if DEBUG
        playback?.cancel()
        playback = nil
        #endif
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
    }

    /// Does nothing when nothing runs – `stop()` is called on every mode and tab change.
    private func stopAudio() {
        let wasRunning = state == .listening || state == .finishing || engine != nil
        stopMicrophone()
        generation += 1
        if #available(iOS 26.0, *) { (dictation as? DictationSession)?.cancel() }
        dictation = nil
        task?.cancel()
        task = nil
        request = nil
        feed.clear()
        if wasRunning { Self.deactivateAudioSession() }
    }

    private func push(level: Double) {
        guard state == .listening else { return }
        levels.removeFirst()
        levels.append(level)
    }

    nonisolated private static func activateAudioSession() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            audioQueue.async {
                continuation.resume(with: Result {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                    // Otherwise iOS mutes every vibration while the microphone runs.
                    try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
                    try session.setActive(true, options: .notifyOthersOnDeactivation)
                })
            }
        }
    }

    nonisolated private static func deactivateAudioSession() {
        audioQueue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    // MARK: Recognition

    private func startRecognition() async {
        assembler.closePart()
        generation += 1
        let current = generation
        #if DEBUG
        if Self.testFile != nil { return actAsRecognizer(generation: current) }
        #endif
        if #available(iOS 26.0, *), let session = await DictationSession(language: Self.language, vocabulary: Self.vocabulary) {
            guard current == generation, state == .listening || state == .finishing else { return session.cancel() }
            do {
                try await session.start(feed: feed) { [weak self] piece, isFinal in
                    guard let self, current == self.generation else { return }
                    if isFinal { self.assembler.append(final: piece) } else { self.assembler.set(volatile: piece) }
                    self.publish()
                } onFailure: { [weak self] in
                    guard let self, current == self.generation, self.state == .listening else { return }
                    // The text stays; the older recogniser goes on from here.
                    self.dictation = nil
                    self.feed.hold()
                    self.startRequest()
                }
                guard current == generation else { return session.cancel() }
                dictation = session
                return
            } catch {
                session.cancel()
            }
        }
        guard current == generation, state == .listening || state == .finishing else { return }
        startRequest()
    }

    private func startRequest() {
        // `isAvailable` is false for a moment after the start although it works – trying tells the truth.
        guard let recognizer else {
            stop()
            state = .unavailable("Die Spracherkennung ist gerade nicht verfügbar.")
            return
        }
        generation += 1
        let current = generation
        assembler.closePart()
        requestEnded = false
        heardSomething = false
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = Self.vocabulary
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition && !deviceFailed
        self.request = request
        nonisolated(unsafe) let sink = request
        let connection = feed.connect { sink.append($0) }
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler(feed: feed, connection: connection) { [weak self] result in
            Task { @MainActor in self?.receive(result, generation: current) }
        })
    }

    private func restartRequest() {
        feed.hold()
        request?.endAudio()
        startRequest()
    }

    private func publish() {
        let text = String(assembler.text.prefix(Self.maxCharacters))
        if text != transcript { transcript = text }
    }

    private func receive(_ result: SpeechResult, generation: Int) {
        guard generation == self.generation else { return }
        if let text = result.text {
            assembler.update(text, endsUtterance: result.endsUtterance, pause: Date.now.timeIntervalSince(lastResult))
            lastResult = .now
            publish()
            heardSomething = true
        }
        guard result.isLast else { return }
        // Failed before the first word: its audio waits in the feed, so even a short hold gets a second chance.
        let retriesOnServer = result.failed && !heardSomething && request?.requiresOnDeviceRecognition == true
        if retriesOnServer { deviceFailed = true }
        // A request ended (time limit, long pause, error): go on with a new one, the audio waits meanwhile.
        guard state == .listening || (state == .finishing && retriesOnServer) else { requestEnded = true; return }
        recentRestarts = recentRestarts.filter { $0.timeIntervalSinceNow > -3 } + [.now]
        if recentRestarts.count > 5 {
            stop()
            state = .unavailable("Die Spracherkennung hat gerade Probleme. Tipp dein Essen einfach ein.")
            return
        }
        startRequest()
        if state == .finishing { request?.endAudio() }
    }

    // MARK: Background callbacks (never main-actor isolated)

    nonisolated private struct SpeechResult: Sendable {
        var text: String?
        /// The recogniser closed an utterance: after a pause it starts over with an empty text.
        var endsUtterance: Bool
        var isLast: Bool
        var failed: Bool
    }

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    /// Audio tap: feeds the recogniser and reports a smoothed RMS level (0…1).
    nonisolated private static func makeTap(feed: AudioFeed, onLevel: @escaping @Sendable (Double) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            feed.append(buffer)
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
        feed: AudioFeed, connection: Int, onResult: @escaping @Sendable (SpeechResult) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let isLast = (result?.isFinal ?? false) || error != nil
            let code = (error as NSError?).map { "\($0.domain) \($0.code)" }
            // "No speech detected" is silence, everything else means that nobody has listened to this audio yet.
            let failed = error != nil && code != "kAFAssistantErrorDomain 1110"
            if result != nil { feed.confirm(connection) }
            if isLast { feed.hold(connection, replay: failed) }
            onResult(SpeechResult(text: result?.bestTranscription.formattedString,
                                  endsUtterance: result?.speechRecognitionMetadata != nil, isLast: isLast, failed: failed))
        }
    }

    #if DEBUG
    /// Starts over after every pause without telling, and ends with an empty final result.
    private func actAsRecognizer(generation current: Int) {
        request = SFSpeechAudioBufferRecognitionRequest()
        requestEnded = false
        let parts: [(at: Double, text: String)] = [
            (0.5, "Also heute Morgen hatte ich zwei Scheiben Vollkornbrot mit Frischkäse"),
            (9, "Dazu ein gekochtes Ei und einen großen Cappuccino"),
            (17, "Mittags gab es dann Hähnchen mit Reis und Brokkoli ungefähr 300 g Reis"),
            (25, "Und am Nachmittag noch einen Proteinriegel und einen Apfel"),
        ]
        Task {
            let start = Date.now
            @MainActor func say(_ text: String?, isLast: Bool = false) {
                receive(SpeechResult(text: text, endsUtterance: isLast, isLast: isLast, failed: false), generation: current)
            }
            for part in parts {
                while state == .listening, Date.now.timeIntervalSince(start) < part.at { try? await Task.sleep(for: .milliseconds(50)) }
                let words = part.text.split(separator: " ")
                for count in 1...words.count where state == .listening {
                    say(words.prefix(count).joined(separator: " "))
                    try? await Task.sleep(for: .milliseconds(280))
                }
            }
            while state == .listening { try? await Task.sleep(for: .milliseconds(50)) }
            say("", isLast: true)
        }
    }

    private func playBack(_ url: URL) {
        let tap = makeTap()
        nonisolated(unsafe) let send = tap
        playback = Task.detached {
            guard let file = try? AVAudioFile(forReading: url) else { return }
            let frames = AVAudioFrameCount(file.processingFormat.sampleRate / 20)
            while !Task.isCancelled, file.framePosition < file.length,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
                  (try? file.read(into: buffer, frameCount: frames)) != nil {
                send(buffer, AVAudioTime(hostTime: 0))
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }
    #endif
}
