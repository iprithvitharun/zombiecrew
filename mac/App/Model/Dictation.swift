import AVFoundation
import HarmonicCore
import Speech

/// The microphone in search (D50): what you say becomes text in the field, live, and never leaves the Mac.
///
/// Two of Apple's recognizers listen at once. The newer one is far better at ordinary speech and knows
/// Indian English, but ignores the names it's given. The other is told your folders' names, so its
/// words win when they name one.
@MainActor @Observable
final class Dictation {
    enum Phase: Equatable {
        case off
        /// Asking for the microphone, or fetching a language the first time.
        case preparing
        case listening
    }

    private(set) var phase = Phase.off
    /// Why it isn't listening.
    private(set) var problem: String?

    @ObservationIgnored private var recorder: Recorder?
    @ObservationIgnored private var onText: ((String) -> Void)?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var silence: Task<Void, Never>?

    /// Listens until you pause for a second and a half, say nothing for eight, or `stop()`. `folders` are
    /// names to expect.
    func start(folders: [URL], onText: @escaping (String) -> Void) {
        guard phase == .off else { return }
        problem = nil
        phase = .preparing
        self.onText = onText
        listening = Task {
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Problem.notAllowed }
                let recorder = Recorder()
                let heard = try await recorder.start(names: folders.map(\.lastPathComponent))
                guard !Task.isCancelled else {
                    await recorder.stop()
                    return
                }
                self.recorder = recorder
                phase = .listening
                stopAfterSilence(of: 8)
                var transcript = Transcript()
                for try await piece in heard {
                    transcript.add(piece)
                    self.onText?(transcript.text(naming: folders))
                    stopAfterSilence(of: 1.5)
                }
            } catch Problem.notAllowed {
                problem = String(
                    localized:
                        "\(AppInfo.name) can't hear you. Allow the microphone in System Settings › Privacy & Security.")
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                problem = String(localized: "Dictation isn't available: \(error.localizedDescription)")
            }
            // Stopped before it began listening: `stop()` has cleaned up, and it may be listening anew.
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    /// Stops the microphone. What was heard last still arrives.
    func stop() {
        silence?.cancel()
        guard let recorder else {
            listening?.cancel()
            finish()
            return
        }
        self.recorder = nil
        Task { await recorder.stop() }
    }

    /// Stops, and lets go of anything still on its way.
    func cancel() {
        onText = nil
        problem = nil
        stop()
    }

    private func stopAfterSilence(of seconds: Double) {
        silence?.cancel()
        silence = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            stop()
        }
    }

    private func finish() {
        silence?.cancel()
        recorder = nil
        phase = .off
    }

    enum Problem: LocalizedError {
        case notAllowed, noLanguage, noMicrophone

        var errorDescription: String? {
            switch self {
            case .notAllowed: nil
            case .noLanguage: String(localized: "macOS has no speech recognition for your language.")
            case .noMicrophone: String(localized: "no microphone was found.")
            }
        }
    }
}

/// One stretch of speech from one of the two recognizers.
nonisolated struct HeardPiece: Sendable {
    let isFromNames: Bool
    let text: String
    let isFinal: Bool
}

/// Puts both recognizers' words together: settled words, then what's still being worked out.
nonisolated struct Transcript {
    private var settled = [false: "", true: ""]
    private var pending = [false: "", true: ""]

    mutating func add(_ piece: HeardPiece) {
        if piece.isFinal {
            settled[piece.isFromNames, default: ""] += piece.text
            pending[piece.isFromNames] = ""
        } else {
            pending[piece.isFromNames] = piece.text
        }
    }

    /// The words, or the version that was told the folders' names when it has heard one of them.
    func text(naming folders: [URL]) -> String {
        let words = full(false), names = full(true)
        if !names.isEmpty, FolderMatcher.folder(for: names, among: folders) != nil { return names }
        return words.isEmpty ? names : words
    }

    private func full(_ fromNames: Bool) -> String {
        ((settled[fromNames] ?? "") + (pending[fromNames] ?? ""))
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    }
}

/// The microphone and both recognizers, off the main actor.
actor Recorder {
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var feed: AsyncStream<AnalyzerInput>.Continuation?

    func start(names: [String]) async throws -> AsyncThrowingStream<HeardPiece, Error> {
        let (modules, heard) = try await Self.recognizers()
        let microphone = engine.inputNode.outputFormat(forBus: 0)
        guard microphone.sampleRate > 0, microphone.channelCount > 0 else { throw Dictation.Problem.noMicrophone }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules),
            let converter = AVAudioConverter(from: microphone, to: format)
        else { throw Dictation.Problem.noLanguage }

        let (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
        let context = AnalysisContext()
        context.contextualStrings = [.general: names]
        analyzer = SpeechAnalyzer(inputSequence: input, modules: modules, analysisContext: context)
        self.feed = feed
        engine.inputNode.installTap(
            onBus: 0, bufferSize: 4096, format: microphone, block: Self.tap(converter, to: format, feed))
        engine.prepare()
        try engine.start()
        return heard
    }

    func stop() async {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        feed?.finish()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
    }

    /// Both recognizers in the closest languages macOS has to yours, and what they hear as one stream.
    static func recognizers() async throws -> ([any SpeechModule], AsyncThrowingStream<HeardPiece, Error>) {
        // Your language as spoken where you are: a Mac in English set to India means Indian English.
        let mine = Locale.current
        let local = Locale(identifier: "\(mine.language.languageCode?.identifier ?? "en")_\(mine.region?.identifier ?? "US")")
        guard let wordsLocale = await SpeechTranscriber.supportedLocale(equivalentTo: local) else {
            throw Dictation.Problem.noLanguage
        }
        let words = SpeechTranscriber(locale: wordsLocale, preset: .progressiveTranscription)
        var modules: [any SpeechModule] = [words]
        var names: DictationTranscriber?
        if let namesLocale = await DictationTranscriber.supportedLocale(equivalentTo: mine) {
            let transcriber = DictationTranscriber(locale: namesLocale, preset: .progressiveShortDictation)
            names = transcriber
            modules.append(transcriber)
        }
        // Nothing to fetch once each language has been used on this Mac.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
        let (heard, pieces) = AsyncThrowingStream<HeardPiece, Error>.makeStream()
        Task { [names] in
            do {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask {
                        for try await result in words.results {
                            pieces.yield(
                                HeardPiece(
                                    isFromNames: false, text: String(result.text.characters), isFinal: result.isFinal))
                        }
                    }
                    if let names {
                        group.addTask {
                            for try await result in names.results {
                                pieces.yield(
                                    HeardPiece(
                                        isFromNames: true, text: String(result.text.characters),
                                        isFinal: result.isFinal))
                            }
                        }
                    }
                    try await group.waitForAll()
                }
                pieces.finish()
            } catch {
                pieces.finish(throwing: error)
            }
        }
        return (modules, heard)
    }

    /// Turns the microphone's sound into what the recognizers take. Runs on the audio thread.
    nonisolated static func tap(
        _ converter: AVAudioConverter, to format: AVAudioFormat, _ feed: AsyncStream<AnalyzerInput>.Continuation
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            let ratio = format.sampleRate / buffer.format.sampleRate
            guard
                let converted = AVAudioPCMBuffer(
                    pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32)
            else { return }
            nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
            converter.convert(to: converted, error: nil) { _, status in
                defer { pending = nil }
                status.pointee = pending == nil ? .noDataNow : .haveData
                return pending
            }
            feed.yield(AnalyzerInput(buffer: converted))
        }
    }
}
