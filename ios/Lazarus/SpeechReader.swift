import AVFoundation
import Foundation

/// Reads a list of utterances aloud with an en-US voice (Requirement 11).
///
/// Speaks only when `speak(_:)` is called from a user tap (11.6). Nothing in
/// `init` or any delegate callback starts speech. Text is never logged.
final class SpeechReader: NSObject, AVSpeechSynthesizerDelegate {

    /// Called on the main queue with `true` when reading starts and `false`
    /// when the whole list finishes, is cancelled, or is stopped.
    var onStateChange: ((Bool) -> Void)?

    /// `true` from `speak(_:)` until the last utterance finishes or reading stops.
    var isSpeaking: Bool {
        return active
    }

    // Strong reference: the synthesizer must outlive each `speak(_:)` call.
    private let synthesizer = AVSpeechSynthesizer()
    // Utterances of the current list. Callbacks for any other utterance
    // (for example from a list replaced by a newer `speak(_:)`) are ignored.
    private var currentUtterances: [AVSpeechUtterance] = []
    private var active = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    deinit {
        synthesizer.delegate = nil
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Stops anything currently being read, then reads each non-empty string in order.
    func speak(_ utterances: [String]) {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        currentUtterances = []

        let voice = AVSpeechSynthesisVoice(language: "en-US")
        var queued: [AVSpeechUtterance] = []
        for text in utterances where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            queued.append(utterance)
        }

        guard !queued.isEmpty else {
            finish()
            return
        }

        configureAudioSession()
        currentUtterances = queued
        for utterance in queued {
            synthesizer.speak(utterance)
        }
        if !active {
            active = true
            notify(true)
        }
    }

    /// Stops reading immediately (11.4, 11.5).
    func stop() {
        currentUtterances = []
        synthesizer.stopSpeaking(at: .immediate)
        finish()
    }

    // MARK: - AVSpeechSynthesizerDelegate

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onMain { [weak self] in
            guard let self = self, let last = self.currentUtterances.last, last === utterance else { return }
            self.currentUtterances = []
            self.finish()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onMain { [weak self] in
            guard let self = self, self.currentUtterances.contains(where: { $0 === utterance }) else { return }
            self.currentUtterances = []
            self.finish()
        }
    }

    // MARK: - Private

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    private func finish() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        guard active else { return }
        active = false
        notify(false)
    }

    private func notify(_ speaking: Bool) {
        onMain { [weak self] in
            self?.onStateChange?(speaking)
        }
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
