import AVFoundation
import Speech

/// Turns what you say into text on this Mac (D37). It only runs on-device, so the audio never leaves
/// the Mac; where on-device recognition isn't available for the language, it says so instead.
nonisolated final class SpeechListener: @unchecked Sendable {
    enum Problem: Error {
        case notAllowed
        case unavailable
    }

    private let engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?

    /// Asks once for speech recognition, then the microphone. macOS remembers both answers.
    static func requestAccess() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Starts listening. `vocabulary` (folder names) helps it spell names it wouldn't know.
    /// `onText` gets the words so far, then `isFinal` once recognition ends.
    func start(vocabulary: [String], onText: @escaping @Sendable (_ text: String, _ isFinal: Bool) -> Void) throws {
        guard
            let recognizer = SFSpeechRecognizer(locale: .current)
                ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
            recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
        else { throw Problem.unavailable }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = false
        request.contextualStrings = Array(vocabulary.prefix(100))
        self.request = request

        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        try engine.start()
        task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                onText(result.bestTranscription.formattedString, result.isFinal)
            } else if error != nil {
                onText("", true)
            }
        }
    }

    /// Stops the microphone; what was heard so far comes back as final.
    func stop() {
        guard request != nil else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
    }

    func cancel() {
        stop()
        task?.cancel()
        task = nil
    }
}
