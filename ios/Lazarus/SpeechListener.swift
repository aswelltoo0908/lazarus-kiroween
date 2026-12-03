import AVFoundation
import Foundation
import Speech

/// Why a listening session ended (Requirements 4.5, 4.7, 5.1, 5.2, 5.3).
enum SpeechListenerFinishReason: Equatable {
    /// The user tapped Done. The transcript is the final result, or the latest
    /// partial when no final result arrived within 3 seconds (4.5).
    case userStopped
    /// The session reached 60 seconds (4.7). The transcript is the latest partial.
    case timeLimit
    /// Recognition failed or ended on its own (5.3). The transcript is the latest partial.
    case recognitionError
    /// An `AVAudioSession` interruption or route/configuration change ended the session (5.3).
    case interrupted
    /// The audio input could not start (5.3). The transcript is the latest partial (usually empty).
    case audioError
    /// Speech recognition or microphone permission was denied (5.1). Nothing was recorded.
    case denied
    /// Speech recognition is restricted on this device (5.1). Nothing was recorded.
    case restricted
    /// The en-US recognizer does not exist or is not available (5.2). Nothing was recorded.
    case recognizerUnavailable
}

/// Voice input seam so the Voice screen can be driven by a fake in tests.
///
/// All callbacks arrive on the main queue. `start()`, `stop()`, and `cancel()`
/// are safe to call repeatedly and in any state.
protocol SpeechListening: AnyObject {
    /// Called once recording has actually begun (after any permission prompts).
    var onStart: (() -> Void)? { get set }
    /// Called with the latest partial Transcript while recording.
    var onPartial: ((String) -> Void)? { get set }
    /// Called exactly once per `start()` that is not cancelled, with the reason and
    /// the best Transcript available (empty for denied, restricted, unavailable).
    var onFinish: ((SpeechListenerFinishReason, String) -> Void)? { get set }
    /// `true` from `start()` until the session ends.
    var isActive: Bool { get }
    /// Begins a session. Ignored when a session is already active.
    func start()
    /// The user tapped Done. Stops recording and delivers the Transcript. No-op when idle.
    func stop()
    /// Ends the session without calling `onFinish` (tab switch, 1.6). No-op when idle.
    func cancel()
}

/// `SFSpeechRecognizer` (en-US) + `AVAudioEngine` listener (Requirements 3.5, 3.7, 4.x, 5.x).
///
/// Never touches the microphone, speech permission, or the audio session before
/// `start()`, which the screen calls only from the user's Talk tap. Audio and
/// Transcript text stay in memory: no logging, no file writes. Lives in the app
/// target only (18.7).
final class SpeechListener: SpeechListening {

    /// Maximum recording length (4.7).
    static let maxDuration: TimeInterval = 60
    /// How long `stop()` waits for a final result (4.5).
    static let finalResultWait: TimeInterval = 3

    var onStart: (() -> Void)?
    var onPartial: ((String) -> Void)?
    var onFinish: ((SpeechListenerFinishReason, String) -> Void)?

    var isActive: Bool {
        return state != .idle
    }

    private enum State {
        case idle
        case starting   // waiting on permission prompts
        case listening  // engine running
        case stopping   // audio stopped, waiting up to 3 s for the final result
    }

    private var state = State.idle
    // Bumped whenever a session ends, so late callbacks from an old session are ignored.
    private var generation = 0
    private var latestTranscript = ""

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let engine = AVAudioEngine()
    private var tapInstalled = false
    private var limitTimer: DispatchWorkItem?
    private var finalWaitTimer: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []

    init() {}

    deinit {
        cancel()
    }

    // MARK: - Public

    func start() {
        runOnMain { [weak self] in
            self?.beginSession()
        }
    }

    func stop() {
        runOnMain { [weak self] in
            self?.stopSession()
        }
    }

    func cancel() {
        runOnMain { [weak self] in
            self?.cancelSession()
        }
    }

    // MARK: - Session control (main queue only)

    private func beginSession() {
        guard state == .idle else { return }
        state = .starting
        generation += 1
        latestTranscript = ""
        let token = generation

        ensureSpeechAuthorization { [weak self] speechStatus in
            guard let self = self, self.generation == token, self.state == .starting else { return }
            switch speechStatus {
            case .denied:
                self.deliver(.denied)
                return
            case .restricted:
                self.deliver(.restricted)
                return
            case .notDetermined:
                self.deliver(.denied)
                return
            case .authorized:
                break
            @unknown default:
                self.deliver(.denied)
                return
            }
            self.ensureMicrophonePermission { [weak self] granted in
                guard let self = self, self.generation == token, self.state == .starting else { return }
                guard granted else {
                    self.deliver(.denied)
                    return
                }
                self.startRecording()
            }
        }
    }

    private func stopSession() {
        switch state {
        case .idle, .stopping:
            return
        case .starting:
            // Done before recording began: nothing was captured.
            deliver(.userStopped)
        case .listening:
            state = .stopping
            cancelLimitTimer()
            stopAudioInput()
            request?.endAudio()
            let token = generation
            let work = DispatchWorkItem { [weak self] in
                guard let self = self, self.generation == token, self.state == .stopping else { return }
                self.deliver(.userStopped)
            }
            finalWaitTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + SpeechListener.finalResultWait, execute: work)
        }
    }

    private func cancelSession() {
        guard state != .idle else { return }
        teardown()
        state = .idle
        generation += 1
        latestTranscript = ""
    }

    // MARK: - Permissions

    private func ensureSpeechAuthorization(_ completion: @escaping (SFSpeechRecognizerAuthorizationStatus) -> Void) {
        let status = SFSpeechRecognizer.authorizationStatus()
        if status != .notDetermined {
            completion(status)
            return
        }
        // Prompt only here, after the user's Talk tap (3.5, 3.7).
        SFSpeechRecognizer.requestAuthorization { newStatus in
            DispatchQueue.main.async {
                completion(newStatus)
            }
        }
    }

    private func ensureMicrophonePermission(_ completion: @escaping (Bool) -> Void) {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            completion(true)
        case .denied:
            completion(false)
        case .undetermined:
            session.requestRecordPermission { granted in
                DispatchQueue.main.async {
                    completion(granted)
                }
            }
        @unknown default:
            completion(false)
        }
    }

    // MARK: - Recording

    private func startRecording() {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            deliver(.recognizerUnavailable)
            return
        }
        self.recognizer = recognizer

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: [])
            try audioSession.setActive(true, options: [])
        } catch {
            deliver(.audioError)
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request

        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            deliver(.audioError)
            return
        }
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        tapInstalled = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            deliver(.audioError)
            return
        }

        let token = generation
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            DispatchQueue.main.async {
                guard let self = self, self.generation == token else { return }
                self.handleRecognition(text: text, isFinal: isFinal, failed: failed)
            }
        }

        observeAudioEvents()
        state = .listening

        let limit = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == token, self.state == .listening else { return }
            self.deliver(.timeLimit)
        }
        limitTimer = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + SpeechListener.maxDuration, execute: limit)

        onStart?()
    }

    private func handleRecognition(text: String?, isFinal: Bool, failed: Bool) {
        guard state == .listening || state == .stopping else { return }
        if let text = text {
            latestTranscript = text
            if state == .listening {
                onPartial?(text)
            }
        }
        if state == .stopping {
            if isFinal || failed {
                deliver(.userStopped)
            }
        } else if isFinal || failed {
            deliver(.recognitionError)
        }
    }

    private func observeAudioEvents() {
        let center = NotificationCenter.default
        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let self = self, self.state == .listening else { return }
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if let raw = raw, AVAudioSession.InterruptionType(rawValue: raw) == .began {
                self.deliver(.interrupted)
            }
        }
        let configChange = center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.state == .listening else { return }
            self.deliver(.interrupted)
        }
        observers = [interruption, configChange]
    }

    // MARK: - Teardown

    /// Ends the session, tears everything down, and reports once on the main queue.
    private func deliver(_ reason: SpeechListenerFinishReason) {
        guard state != .idle else { return }
        let transcript = latestTranscript
        teardown()
        state = .idle
        generation += 1
        latestTranscript = ""
        onFinish?(reason, transcript)
    }

    /// Stops audio input and the recognition task, then returns the audio session
    /// to `.playback` so replies use the built-in speaker (4.10). Synchronous, so
    /// input is off well inside 1 second.
    private func teardown() {
        cancelLimitTimer()
        finalWaitTimer?.cancel()
        finalWaitTimer = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []

        stopAudioInput()
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil

        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.playback, mode: .default, options: [])
    }

    /// Removes the input tap and stops the engine. Safe to call repeatedly.
    private func stopAudioInput() {
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if engine.isRunning {
            engine.stop()
        }
    }

    private func cancelLimitTimer() {
        limitTimer?.cancel()
        limitTimer = nil
    }

    private func runOnMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
