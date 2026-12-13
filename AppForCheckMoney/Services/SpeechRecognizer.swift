import AVFoundation
import Foundation
import Speech

@MainActor
final class SpeechRecognizer: ObservableObject {
    enum Status: Equatable {
        case idle
        case requestingPermission
        case listening
        case unavailable(String)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var transcript: String = ""
    @Published private(set) var isAuthorized = false

    /// Fired once when listening ends with the final transcript (silence timeout, stop, or isFinal).
    var onUtteranceFinished: ((String) -> Void)?

    /// Fired when the engine is torn down by interruption / route / scene background
    /// without delivering `onUtteranceFinished` (empty cancel). UI must reset MicHoldSession.
    var onEngineAbandoned: (() -> Void)?

    /// When false (hold-to-talk), only an explicit `stop()` ends the utterance — no silence timer.
    var allowsSilenceFinish = true

    /// Silence window used when `allowsSilenceFinish` is true (locked free dictation uses 60s).
    var silenceFinishNanoseconds: UInt64 = MicHoldSession.defaultSilenceNanoseconds

    /// One recognition task per candidate language, all fed from the same mic tap.
    private final class Lane {
        let localeId: String
        let isPreferred: Bool
        let request: SFSpeechAudioBufferRecognitionRequest
        var task: SFSpeechRecognitionTask?
        var lastPartial = ""
        var finalText: String?
        var confidence: Double = 0
        var done = false
        var failed = false

        init(localeId: String, isPreferred: Bool, request: SFSpeechAudioBufferRecognitionRequest) {
            self.localeId = localeId
            self.isPreferred = isPreferred
            self.request = request
        }

        var bestText: String {
            if let finalText, !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return finalText
            }
            return lastPartial
        }

        var candidate: SpeechLanguagePicker.Candidate {
            .init(localeId: localeId, text: bestText, confidence: confidence, isPreferred: isPreferred)
        }
    }

    private var audioEngine: AVAudioEngine?
    private var lanes: [Lane] = []
    private var recognizers: [SFSpeechRecognizer] = []
    private var preferredLocaleId: String?
    /// App / phone wants Belarusian: ru-RU only (no English parallel lane).
    private var wantsBelarusianContext = false
    private var silenceTask: Task<Void, Never>?
    private var releaseTailTask: Task<Void, Never>?
    private var didEmitFinished = false
    private var tapInstalled = false
    /// True only while a real recording session owns the shared AVAudioSession.
    private var sessionOwned = false
    /// Finger still wants listening — blocks late async `start()` after a quick release.
    private var wantsListening = false
    /// Last applied speech preference + app language (skip rebuilding recognizers when unchanged).
    private var lastPlanSignature: String?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var engineConfigObserver: NSObjectProtocol?
    /// Serial queue for AVAudioSession setCategory / setActive — never on the main thread.
    private static let sessionQueue = DispatchQueue(label: "app.checkmoney.audio-session", qos: .userInitiated)
    /// After finger-up: keep the recognition task alive briefly so trailing words / `isFinal` can land.
    private let releaseTailNanoseconds: UInt64 = 450_000_000

    var isAvailable: Bool {
        let auth = SFSpeechRecognizer.authorizationStatus()
        guard auth != .denied, auth != .restricted else { return false }
        return recognizers.contains { $0.isAvailable }
    }

    var isListening: Bool { status == .listening }

    /// True while the 450ms release-tail flush is still running (status stays `.listening`).
    var isFinishingReleaseTail: Bool { releaseTailTask != nil }

    init() {
        applyLocalePlan()
        if recognizers.isEmpty {
            status = .unavailable(L10n.string("voice.unsupported"))
        }
        observeSessionEvents()
    }

    private func applyLocalePlan(force: Bool = false) {
        let signature = "\(SpeechRecognitionLanguage.current.rawValue)|\(L10n.languageCode)"
        if !force, signature == lastPlanSignature, !recognizers.isEmpty { return }
        lastPlanSignature = signature
        let supported = Set(SFSpeechRecognizer.supportedLocales().map(\.identifier))
        let plan = SpeechLanguagePicker.plannedLocales(
            phoneLanguages: Locale.preferredLanguages,
            regionCode: Locale.current.region?.identifier,
            supported: supported,
            appLanguageCode: L10n.languageCode,
            speechPreference: SpeechRecognitionLanguage.current
        )
        preferredLocaleId = plan.preferred
        wantsBelarusianContext = plan.belarusianContext
        // Preferenced / Auto plan hard-binds one language family — never invent be-BY.
        recognizers = plan.locales.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
    }

    func prepare() async {
        applyLocalePlan()
        guard !recognizers.isEmpty else {
            status = .unavailable(L10n.string("voice.unsupported"))
            return
        }

        status = .requestingPermission
        let speechOk = await requestSpeechAuth()
        let micOk = await requestMicAuth()

        isAuthorized = speechOk && micOk
        if !isAuthorized {
            status = .unavailable(L10n.string("voice.permissionDenied"))
        } else {
            status = .idle
            // Permissions alone never touch the session; `prewarmAudioPath`
            // picks light vs full based on whether other audio is playing.
            prewarmAudioPath()
        }
    }

    /// Warm the speech path for a fast first hold.
    /// - Other audio playing → **light**: recognizers + engine shell only
    ///   (no `setCategory` / `setActive` — Music / Spotify keep playing).
    /// - Silence → **full**: activate `.playAndRecord` early for max speed.
    /// Call again on every foreground so the branch tracks live music state.
    func prewarmAudioPath() {
        applyLocalePlan()
        // Touch recognizer availability so the first hold skips cold locale setup.
        _ = recognizers.map(\.isAvailable)

        // Never change session ownership while a real utterance is in flight.
        guard !isListening, !wantsListening, releaseTailTask == nil else { return }

        if Self.isForeignAudioPlaying() {
            prewarmLightPath()
        } else {
            prewarmFullPath()
        }
    }

    /// True when Music / Spotify / podcasts own the route — light prewarm only.
    static func isForeignAudioPlaying(
        session: AVAudioSession = .sharedInstance()
    ) -> Bool {
        session.isOtherAudioPlaying || session.secondaryAudioShouldBeSilencedHint
    }

    /// Light prewarm: recognizers already warmed; create engine shell without
    /// activating AVAudioSession. If a previous full prewarm still owns the
    /// session, release it so background music continues.
    /// Never calls `prepare()` / `start()` — those need a live input/output node.
    private func prewarmLightPath() {
        if sessionOwned {
            deactivateSessionNotifyingOthers()
        }
        if audioEngine == nil {
            audioEngine = AVAudioEngine()
        }
        // Do not start the engine and do not setCategory / setActive.
    }

    /// Full prewarm: nothing else is playing, so activate the session early
    /// and prepare the engine for the fastest possible finger-down start.
    /// Activation runs off the main thread; missing I/O → quiet light fallback (no crash).
    private func prewarmFullPath() {
        Task { @MainActor in
            do {
                try await activateSessionForSpeech()
            } catch {
                prewarmLightPath()
                return
            }
            guard !isListening, !wantsListening, releaseTailTask == nil else { return }
            guard Self.sessionInputAvailable() else {
                // Activated but no mic route yet — keep session for a fast start, skip prepare.
                if audioEngine == nil {
                    audioEngine = AVAudioEngine()
                }
                return
            }
            if audioEngine == nil {
                audioEngine = AVAudioEngine()
            }
            guard let engine = audioEngine else { return }
            guard Self.engineHasUsableIO(engine) else {
                // No input/output node — skip prepare rather than crash AVAEInternal.
                return
            }
            engine.prepare()
        }
    }

    /// Background / inactive: drop a full-prewarm session so Music can start
    /// while the app is not using the mic. No-op during a real recording.
    func releaseIdlePrewarmSession() {
        guard !isListening, !wantsListening, releaseTailTask == nil else { return }
        guard sessionOwned else { return }
        deactivateSessionNotifyingOthers()
    }

    func start() {
        wantsListening = true
        applyLocalePlan()
        let available = recognizers.filter(\.isAvailable)
        guard !available.isEmpty else {
            wantsListening = false
            status = .unavailable(L10n.string("voice.unsupported"))
            return
        }
        guard isAuthorized else {
            Task {
                await prepare()
                guard wantsListening, isAuthorized else { return }
                start()
            }
            return
        }

        cancelSilenceWatch()
        cancelReleaseTail()
        // Soft reset before a new utterance; keep session ownership when already active.
        teardownEngine(deactivateSession: false, keepEngineShell: true)
        cancelLanes()
        transcript = ""
        didEmitFinished = false

        // Privacy: on-device ASR only. Hard preference — never fall through to another
        // language's model (English ASR turns Russian / Belarusian into Latin junk).
        let resolved = SpeechRecognitionLanguage.current.resolved(appLanguageCode: L10n.languageCode)
        var onDevice = available.filter(\.supportsOnDeviceRecognition)
        switch resolved {
        case .russian, .belarusian:
            onDevice = onDevice.filter {
                SpeechLanguagePicker.languageCode(of: $0.locale.identifier) == "ru"
            }
        case .english:
            onDevice = onDevice.filter {
                SpeechLanguagePicker.languageCode(of: $0.locale.identifier) == "en"
            }
        }
        guard !onDevice.isEmpty else {
            wantsListening = false
            status = .unavailable(L10n.string("voice.onDeviceUnavailable"))
            return
        }

        // Session activation is off the main thread so setActive cannot freeze UI.
        Task { @MainActor in
            do {
                try await activateSessionForSpeech()
            } catch {
                wantsListening = false
                status = .failed(Self.friendlySessionError(error))
                return
            }
            guard wantsListening else {
                // Finger already up while we were activating — don't leave a zombie session.
                teardownEngine(deactivateSession: true)
                status = .idle
                return
            }
            beginListening(onDevice: onDevice)
        }
    }

    /// Engine + lanes after the session is active. Shows a normal error when I/O is missing.
    private func beginListening(onDevice: [SFSpeechRecognizer]) {
        let beHints = BelarusianVoiceSupport.contextualStrings
        let preferredId = preferredLocaleId
        let newLanes: [Lane] = onDevice.map { recognizer in
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            request.requiresOnDeviceRecognition = true
            let id = recognizer.locale.identifier
            // be-BY is not an Apple Speech locale - bias the Russian model only for BE mode.
            if wantsBelarusianContext, SpeechLanguagePicker.languageCode(of: id) == "ru" {
                request.contextualStrings = beHints
            }
            // Locale.identifier may be ru_RU while the plan uses ru-RU.
            let isPreferred = SpeechLanguagePicker.sameLocale(id, preferredId)
            return Lane(localeId: id, isPreferred: isPreferred, request: request)
        }
        let requests = newLanes.map(\.request)

        guard Self.sessionInputAvailable() else {
            wantsListening = false
            teardownEngine(deactivateSession: true)
            status = .failed(L10n.string("voice.sessionFailed"))
            return
        }

        let audioEngine = self.audioEngine ?? AVAudioEngine()
        guard Self.engineHasUsableIO(audioEngine) else {
            wantsListening = false
            self.audioEngine = nil
            teardownEngine(deactivateSession: true)
            status = .failed(L10n.string("voice.sessionFailed"))
            return
        }

        let input = audioEngine.inputNode
        let format = Self.inputFormat(for: input)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            wantsListening = false
            teardownEngine(deactivateSession: true)
            status = .failed(L10n.string("voice.sessionFailed"))
            return
        }

        if tapInstalled {
            Self.safeRemoveTap(from: audioEngine)
            tapInstalled = false
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            for request in requests {
                request.append(buffer)
            }
        }
        tapInstalled = true

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            wantsListening = false
            teardownEngine(deactivateSession: true)
            status = .failed(Self.friendlySessionError(error))
            return
        }

        self.audioEngine = audioEngine
        observeEngineConfiguration(audioEngine)
        lanes = newLanes
        status = .listening

        for (recognizer, lane) in zip(onDevice, newLanes) {
            let laneId = ObjectIdentifier(lane)
            lane.task = recognizer.recognitionTask(with: lane.request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self, let lane = self.lanes.first(where: { ObjectIdentifier($0) == laneId }) else { return }
                    self.handle(result: result, error: error, on: lane)
                }
            }
        }
    }

    private func handle(result: SFSpeechRecognitionResult?, error: Error?, on lane: Lane) {
        if let result {
            let text = result.bestTranscription.formattedString
            if result.isFinal {
                lane.finalText = text
                lane.done = true
                let segments = result.bestTranscription.segments
                if !segments.isEmpty {
                    lane.confidence = Double(segments.map(\.confidence).reduce(0, +)) / Double(segments.count)
                }
            } else {
                lane.lastPartial = text
            }
            refreshLiveTranscript()
            if lanes.allSatisfy(\.done) {
                // Every language has a final — finish without waiting out the tail.
                emitFinishedAndCleanup()
                return
            }
            if result.isFinal {
                beginGracefulStop()
            } else if !text.isEmpty {
                scheduleSilenceFinish()
            }
        }
        if let error {
            lane.done = true
            let ns = error as NSError
            // Cancellation / no-speech after endAudio is expected during graceful stop.
            let benign = ns.domain == "kAFAssistantErrorDomain"
                && (ns.code == 216 || ns.code == 203 || ns.code == 1110)
            if !benign {
                lane.failed = true
            }
            if lanes.allSatisfy(\.failed) {
                wantsListening = false
                cancelSilenceWatch()
                cancelReleaseTail()
                cancelLanes()
                teardownEngine(deactivateSession: true)
                didEmitFinished = true
                if case .failed = status {
                    // keep existing failed message
                } else {
                    status = .failed(UserFacingError.speech(error))
                }
                onEngineAbandoned?()
                return
            }
            if lanes.allSatisfy(\.done), status == .listening || releaseTailTask != nil {
                emitFinishedAndCleanup()
            }
        }
    }

    private func refreshLiveTranscript() {
        if let best = SpeechLanguagePicker.pick(lanes.map(\.candidate), parse: Self.parseSignal) {
            transcript = best.text
        }
    }

    private static func parseSignal(_ text: String) -> SpeechLanguagePicker.ParseSignal {
        let draft = SharedVoiceParser.parse(rawText: text, categories: SharedSeed.voiceSelfCheckCategories)
        return .init(
            hasAmount: (draft.amount ?? 0) > 0,
            categoryMatched: draft.categoryMatchedByKeyword,
            hasCurrency: draft.currencyRaw != nil
        )
    }

    private func cancelLanes() {
        for lane in lanes {
            lane.task?.cancel()
        }
        lanes = []
    }

    /// Hold-to-talk finger-up / stop: stop capturing audio, wait briefly for trailing partials / `isFinal`, then emit.
    func stop() {
        wantsListening = false
        beginGracefulStop()
    }

    /// Drop the in-flight utterance without calling `onUtteranceFinished` (Telegram-style cancel).
    func cancel() {
        wantsListening = false
        cancelSilenceWatch()
        cancelReleaseTail()
        cancelLanes()
        teardownEngine(deactivateSession: true)
        transcript = ""
        didEmitFinished = true
        if case .failed = status {
            // keep failed UI state
        } else {
            status = .idle
        }
    }

    /// App entered background / inactive: finish with a draft when we have text, otherwise cancel.
    /// Always leaves status idle and deactivates the session (Music can unduck).
    func abandonForBackground() {
        wantsListening = false
        guard isListening || releaseTailTask != nil || sessionOwned else {
            recoverStaleFailedStatus()
            return
        }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            cancel()
            onEngineAbandoned?()
        } else {
            emitFinishedAndCleanup()
        }
    }

    /// Clear a stuck `.failed` so the mic button can be pressed again after interruptions.
    func recoverStaleFailedStatus() {
        if case .failed = status, !isListening, releaseTailTask == nil {
            status = .idle
        }
    }

    func clearTranscript() {
        transcript = ""
        for lane in lanes {
            lane.lastPartial = ""
            lane.finalText = nil
        }
    }

    // MARK: - Session

    /// Policy mirrored by `scripts/audio-session-selftest.mjs`.
    /// Light prewarm when foreign audio plays; full prewarm (early activate)
    /// only when silent. Recording always activates with mix preferred / duck
    /// fallback and releases with `.notifyOthersOnDeactivation`.
    /// Session setCategory/setActive always run off the main thread.
    enum AudioSessionPolicy {
        static let category = "playAndRecord"
        static let preferMixWithOthersOnStart = true
        static let duckOthers = true
        static let notifyOthersOnDeactivation = true
        static let prepareMustNotActivate = true
        static let lightPrewarmWhenOtherAudioPlaying = true
        static let lightPrewarmMustNotTouchSession = true
        static let fullPrewarmWhenSilent = true
        static let fullPrewarmMayActivateSession = true
        static let recheckPrewarmOnForeground = true
        static let releaseIdlePrewarmOnBackground = true
        static let sessionActivationOffMainThread = true
        static let guardEngineIOBeforePrepare = true
    }

    /// Configure + activate AVAudioSession for SFSpeechRecognizer input.
    /// Used from `start()` and from full (silent) prewarm only — never from
    /// light prewarm while Music / Spotify is playing.
    /// All `setCategory` / `setActive` work runs on `sessionQueue` (not MainActor).
    private func activateSessionForSpeech() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Self.sessionQueue.async {
                do {
                    try Self.configureAndActivateSessionSync()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        sessionOwned = true
    }

    /// Synchronous session work — call only from `sessionQueue`.
    nonisolated private static func configureAndActivateSessionSync() throws {
        let session = AVAudioSession.sharedInstance()

        // Prefer mixWithOthers so background music keeps playing at full level when possible.
        // Fall back to duckOthers / mix+duck if the session rejects the softer options.
        var activated = false
        let attempts: [(AVAudioSession.Mode, AVAudioSession.CategoryOptions)] = [
            (.measurement, [.mixWithOthers, .defaultToSpeaker]),
            (.default, [.mixWithOthers, .defaultToSpeaker]),
            (.measurement, [.duckOthers, .defaultToSpeaker]),
            (.default, [.duckOthers, .mixWithOthers, .defaultToSpeaker]),
        ]
        for (mode, options) in attempts {
            do {
                try session.setCategory(.playAndRecord, mode: mode, options: options)
                try? session.setPreferredSampleRate(44_100)
                try? session.setPreferredIOBufferDuration(0.005)
                try session.setActive(true)
                activated = true
                break
            } catch {
                continue
            }
        }
        if !activated {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.duckOthers, .mixWithOthers, .defaultToSpeaker]
            )
            try session.setActive(true)
        }
    }

    private func deactivateSessionNotifyingOthers() {
        guard sessionOwned else { return }
        sessionOwned = false
        Self.sessionQueue.async {
            try? AVAudioSession.sharedInstance()
                .setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    /// Mic hardware / permission route present (safe before touching `inputNode`).
    nonisolated private static func sessionInputAvailable(
        session: AVAudioSession = .sharedInstance()
    ) -> Bool {
        session.isInputAvailable
    }

    /// True when the engine exposes a usable input (or output) format.
    /// Call only after the session is active for recording — accessing `inputNode`
    /// before that can throw `com.apple.coreaudio.avfaudio`.
    nonisolated private static func engineHasUsableIO(_ engine: AVAudioEngine) -> Bool {
        guard sessionInputAvailable() else { return false }
        let inputFormat = engine.inputNode.outputFormat(forBus: 0)
        if inputFormat.sampleRate > 0, inputFormat.channelCount > 0 {
            return true
        }
        let outputFormat = engine.outputNode.inputFormat(forBus: 0)
        return outputFormat.sampleRate > 0 && outputFormat.channelCount > 0
    }

    /// Idempotent tap removal — no-op when I/O is already gone (Stop / background).
    nonisolated private static func safeRemoveTap(from engine: AVAudioEngine) {
        guard sessionInputAvailable() else { return }
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        engine.inputNode.removeTap(onBus: 0)
    }

    private static func inputFormat(for input: AVAudioInputNode) -> AVAudioFormat {
        let hardware = input.outputFormat(forBus: 0)
        if hardware.sampleRate > 0, hardware.channelCount > 0 {
            return hardware
        }
        return AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 1,
            interleaved: false
        ) ?? hardware
    }

    private static func friendlySessionError(_ error: Error) -> String {
        UserFacingError.speech(error)
    }

    // MARK: - Lifecycle helpers

    /// Re-arm silence auto-finish after entering locked free-dictation (partials alone
    /// never schedule while `allowsSilenceFinish` was false during hold).
    func armSilenceFinishIfNeeded() {
        guard allowsSilenceFinish, status == .listening, releaseTailTask == nil else { return }
        scheduleSilenceFinish()
    }

    private func scheduleSilenceFinish() {
        guard allowsSilenceFinish else { return }
        cancelSilenceWatch()
        let wait = silenceFinishNanoseconds
        silenceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: wait)
            guard !Task.isCancelled else { return }
            guard status == .listening else { return }
            beginGracefulStop()
        }
    }

    private func cancelSilenceWatch() {
        silenceTask?.cancel()
        silenceTask = nil
    }

    private func cancelReleaseTail() {
        releaseTailTask?.cancel()
        releaseTailTask = nil
    }

    /// End mic input but leave the recognition task alive for a short flush window.
    private func beginGracefulStop() {
        cancelSilenceWatch()
        guard !didEmitFinished else { return }

        // Already in the tail window — don’t restart it.
        if releaseTailTask != nil {
            return
        }

        for lane in lanes {
            lane.request.endAudio()
        }

        if let engine = audioEngine {
            if tapInstalled {
                Self.safeRemoveTap(from: engine)
                tapInstalled = false
            }
            if engine.isRunning {
                engine.stop()
            }
        }
        // Keep tasks + requests until emit — Apple delivers final/partial after endAudio.

        releaseTailTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: releaseTailNanoseconds)
            guard !Task.isCancelled else { return }
            emitFinishedAndCleanup()
        }
    }

    private func emitFinishedAndCleanup() {
        wantsListening = false
        cancelSilenceWatch()
        cancelReleaseTail()

        let best = SpeechLanguagePicker.pick(lanes.map(\.candidate), parse: Self.parseSignal)
        let text = (best?.text ?? transcript).trimmingCharacters(in: .whitespacesAndNewlines)
        transcript = text

        cancelLanes()
        teardownEngine(deactivateSession: true, keepEngineShell: true)

        if case .failed = status {
            // keep failed UI state
        } else {
            status = .idle
        }

        guard !didEmitFinished else { return }
        didEmitFinished = true
        onUtteranceFinished?(text)
    }

    private func teardownEngine(deactivateSession: Bool, keepEngineShell: Bool = false) {
        if let engine = audioEngine {
            if tapInstalled {
                Self.safeRemoveTap(from: engine)
                tapInstalled = false
            }
            if engine.isRunning {
                engine.stop()
            }
            if !keepEngineShell {
                clearEngineConfigurationObserver()
                audioEngine = nil
            }
        }

        if deactivateSession {
            deactivateSessionNotifyingOthers()
        }
    }

    private func observeSessionEvents() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                self?.handleInterruption(notification)
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isListening else { return }
                let inputs = AVAudioSession.sharedInstance().currentRoute.inputs
                if inputs.isEmpty {
                    // Prefer a clean end over `.failed` — failed used to freeze the mic button.
                    self.forceEndFromSystemEvent()
                }
            }
        }
    }

    private func observeEngineConfiguration(_ engine: AVAudioEngine) {
        clearEngineConfigurationObserver()
        engineConfigObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isListening || self.releaseTailTask != nil else { return }
                // Hardware route swapped under us — end cleanly; never leave a half-dead tap.
                self.forceEndFromSystemEvent()
            }
        }
    }

    private func clearEngineConfigurationObserver() {
        if let engineConfigObserver {
            NotificationCenter.default.removeObserver(engineConfigObserver)
            self.engineConfigObserver = nil
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard
            let info = notification.userInfo,
            let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: typeValue)
        else { return }

        switch type {
        case .began:
            // Phone call / Siri / other app: stop cleanly so UI + MicHoldSession can resync.
            forceEndFromSystemEvent()
        case .ended:
            break
        @unknown default:
            break
        }
    }

    /// Interruption / empty route: keep draft when possible; never leave `.failed` + locked UI.
    private func forceEndFromSystemEvent() {
        guard isListening || releaseTailTask != nil || sessionOwned else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            cancelSilenceWatch()
            cancelReleaseTail()
            cancelLanes()
            teardownEngine(deactivateSession: true)
            transcript = ""
            didEmitFinished = true
            status = .idle
            onEngineAbandoned?()
        } else {
            emitFinishedAndCleanup()
        }
    }

    private func requestSpeechAuth() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicAuth() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}

/// Picks the transcript to trust when recognizers for several languages heard the same audio.
/// Pure logic; mirrored in `scripts/voice-language-selftest.mjs`.
enum SpeechLanguagePicker {
    struct Plan: Equatable {
        /// Recognizer locales to run in parallel, preferred first.
        var locales: [String]
        /// Recognizer locale for the phone / app language (wins ties), `nil` when neither is ru / be / en.
        var preferred: String?
        /// App or phone wants Belarusian — ru-RU lane gets BE contextualStrings; no be-BY recognizer exists.
        var belarusianContext: Bool
    }

    struct Candidate: Equatable {
        var localeId: String
        var text: String
        var confidence: Double
        var isPreferred: Bool
    }

    struct ParseSignal: Equatable {
        var hasAmount: Bool
        var categoryMatched: Bool
        var hasCurrency: Bool
    }

    /// A non-phone language must beat the phone language by more than this to win.
    /// Below one parse point, so an extra amount / category / currency always decides.
    static let preferredMargin = 0.6

    /// Small boost when the transcript still looks Belarusian (ў/і/дз or BE lexicon).
    /// Below `preferredMargin`, so it never overrides a full parse point alone.
    static let belarusianHintBonus = 0.35

    /// One hard-bound language family per plan — no parallel English lane for Russian /
    /// Belarusian speech (that produced «The boy the product…» / «Pero Lo»).
    /// Belarusian has no Apple recognizer, so `be` goes through `ru-RU` + BE context.
    static func plannedLocales(
        phoneLanguages: [String],
        regionCode: String?,
        supported: Set<String>,
        appLanguageCode: String? = nil,
        speechPreference: SpeechRecognitionLanguage = .automatic
    ) -> Plan {
        func isSupported(_ id: String) -> Bool {
            supported.isEmpty || supported.contains(id) || supported.contains(id.replacingOccurrences(of: "-", with: "_"))
        }
        func englishLocale(tag: String?) -> String {
            var regions: [String] = []
            if let tag {
                let parts = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
                if let region = parts.dropFirst().last(where: { $0.count == 2 && $0 == $0.uppercased() }) {
                    regions.append(region)
                }
            }
            if let regionCode { regions.append(regionCode.uppercased()) }
            for region in regions where isSupported("en-\(region)") {
                return "en-\(region)"
            }
            return "en-US"
        }

        let resolved = speechPreference.resolved(appLanguageCode: appLanguageCode)
        // phoneLanguages retained for english region hints only (en-GB vs en-US).
        let phoneEnglishTag = phoneLanguages.first { languageCode(of: $0) == "en" }

        switch resolved {
        case .russian:
            let locales = isSupported("ru-RU") ? ["ru-RU"] : []
            return Plan(
                locales: locales,
                preferred: locales.isEmpty ? nil : "ru-RU",
                belarusianContext: false
            )
        case .belarusian:
            let locales = isSupported("ru-RU") ? ["ru-RU"] : []
            return Plan(
                locales: locales,
                preferred: locales.isEmpty ? nil : "ru-RU",
                belarusianContext: true
            )
        case .english:
            let en = englishLocale(tag: phoneEnglishTag)
            let locales = isSupported(en) ? [en] : []
            return Plan(
                locales: locales,
                preferred: locales.isEmpty ? nil : en,
                belarusianContext: false
            )
        }
    }

    static func languageCode(of tag: String) -> String {
        String(tag.lowercased().prefix { $0 != "-" && $0 != "_" })
    }

    /// `Locale.identifier` often returns `ru_RU` while plans use `ru-RU`.
    static func sameLocale(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        let norm: (String) -> String = {
            $0.replacingOccurrences(of: "_", with: "-").lowercased()
        }
        return norm(a) == norm(b)
    }

    /// Parse quality first (amount 4, category 3, currency 1), then recognizer confidence,
    /// minus a penalty for Cyrillic in an English transcript (that audio was not English),
    /// plus a small be-hint when the transcript still looks Belarusian.
    static func score(_ candidate: Candidate, signal: ParseSignal) -> Double {
        var score = 0.0
        if signal.hasAmount { score += 4 }
        if signal.categoryMatched { score += 3 }
        if signal.hasCurrency { score += 1 }
        score += 0.5 * min(max(candidate.confidence, 0), 1)
        if languageCode(of: candidate.localeId) == "en" {
            score -= cyrillicShare(candidate.text)
        }
        if languageCode(of: candidate.localeId) == "ru",
           BelarusianVoiceSupport.looksBelarusian(candidate.text) {
            score += belarusianHintBonus
        }
        return score
    }

    static func cyrillicShare(_ text: String) -> Double {
        var letters = 0
        var cyrillic = 0
        for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
            letters += 1
            if (0x0400...0x04FF).contains(scalar.value) { cyrillic += 1 }
        }
        return letters == 0 ? 0 : Double(cyrillic) / Double(letters)
    }

    static func pick(_ candidates: [Candidate], parse: (String) -> ParseSignal) -> Candidate? {
        let scored = candidates
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { (candidate: $0, score: score($0, signal: parse($0.text))) }
        guard var best = scored.first else { return nil }
        for entry in scored.dropFirst() where entry.score > best.score {
            best = entry
        }
        if let preferred = scored.first(where: { $0.candidate.isPreferred }),
           preferred.score >= best.score - preferredMargin {
            return preferred.candidate
        }
        return best.candidate
    }
}
