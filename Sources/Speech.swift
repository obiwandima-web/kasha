import AVFoundation
import Speech
import Translation

struct Heard { let text: String; let start: Double; let length: Double; let final: Bool }

/// Apple's on-device engines: the newer one where it knows the language, the dictation one (Russian, Dutch…) elsewhere.
enum Engine {
    case main(SpeechTranscriber), dictation(DictationTranscriber)

    var module: any SpeechModule { switch self { case .main(let m): return m; case .dictation(let m): return m } }

    static func make(_ lang: String, live: Bool) async throws -> Engine {
        let want = Locale(identifier: lang)
        // supportedLocale(equivalentTo:) answers ru_RU even for the engine without Russian, so trust only the list.
        func pick(_ list: [Locale]) -> Locale? {
            list.first { $0.identifier(.bcp47) == want.identifier(.bcp47) } ?? list.first { $0.language.languageCode == want.language.languageCode }
        }
        if let l = pick(await SpeechTranscriber.supportedLocales) {
            return .main(SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: live ? [.volatileResults, .fastResults] : [], attributeOptions: [.audioTimeRange]))
        }
        if let l = pick(await DictationTranscriber.supportedLocales) {
            return .dictation(DictationTranscriber(locale: l, contentHints: [], transcriptionOptions: [.punctuation],
                                                   reportingOptions: live ? [.volatileResults, .frequentFinalization] : [.frequentFinalization], attributeOptions: [.audioTimeRange]))
        }
        throw KashaError(code: "language")
    }

    func results(_ f: @escaping (Heard) async -> Void) async throws {
        func h(_ s: AttributedString, _ r: CMTimeRange, _ fin: Bool) -> Heard {
            // The range can start before the first word, so take the time of the words themselves when it is there.
            let words = s.runs.compactMap { $0.audioTimeRange }
            let a = words.first?.start.seconds ?? r.start.seconds, b = words.last?.end.seconds ?? r.end.seconds
            return Heard(text: String(s.characters).trimmingCharacters(in: .whitespacesAndNewlines), start: a, length: max(0, b - a), final: fin)
        }
        func phrase(_ x: Heard) -> Heard { Heard(text: x.text.prefix(1).uppercased() + x.text.dropFirst(), start: x.start, length: x.length, final: true) }
        switch self {
        case .main(let m): for try await r in m.results { await f(h(r.text, r.range, r.isFinal)) }
        case .dictation(let m): for try await r in m.results {
            guard r.isFinal else { await f(h(r.text, r.range, false)); continue }
            // This engine writes no full stops, so a pause between words ends a phrase.
            // Inside a phrase word times touch each other; even a short breath shows up as a gap.
            var part = AttributedString(), last: Double?, any = false, n = 0
            let runs = Array(r.text.runs)
            for (i, run) in runs.enumerated() {
                if let w = run.audioTimeRange {
                    if let l = last, w.start.seconds - l >= 0.1, n >= 4, runs.count - i >= 3 {
                        await f(phrase(h(part, r.range, true))); part = AttributedString(); any = true; n = 0
                    }
                    last = w.end.seconds; n += 1
                }
                part += AttributedString(r.text[run.range])
            }
            let rest = phrase(h(part, r.range, true))
            if !rest.text.isEmpty || !any { await f(rest) }
        }
        }
    }

    static func install(_ lang: String, keep: String = "", _ progress: @escaping (Double) -> Void) async throws {
        let e = try await make(lang, live: true)
        // An app may hold only a few languages at once: let go of the oldest one.
        let held = await AssetInventory.reservedLocales
        if held.count >= AssetInventory.maximumReservedLocales, let old = held.first(where: { $0.language.languageCode != Locale(identifier: keep).language.languageCode }) { _ = await AssetInventory.release(reservedLocale: old) }
        guard let r = try await AssetInventory.assetInstallationRequest(supporting: [e.module]) else { return }
        let o = r.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
        defer { o.invalidate() }
        try await r.downloadAndInstall()
    }

    static func ready(_ lang: String) async -> Bool {
        guard let e = try? await make(lang, live: true) else { return false }
        return await AssetInventory.status(forModules: [e.module]) == .installed
    }

    static func languages() async -> [[String: Any]] {
        let main = await SpeechTranscriber.supportedLocales, dict = await DictationTranscriber.supportedLocales
        let best = Set(main.compactMap { $0.language.languageCode?.identifier })
        let all = main + dict.filter { !best.contains($0.language.languageCode?.identifier ?? "") }
        return all.map { ["id": $0.identifier(.bcp47), "best": best.contains($0.language.languageCode?.identifier ?? "")] }
    }
}

/// One recogniser for one language. A side gets a new one when the language changes in the middle of a meeting.
final class Ear {
    let lang: String
    private let analyzer: SpeechAnalyzer, input: AsyncStream<AnalyzerInput>.Continuation, format: AVAudioFormat, shift = Shift()
    private var reader: Task<Void, Never>?, converter: AVAudioConverter?, fed = false

    /// The recogniser counts time from the first sound it gets; the meeting may be well under way by then.
    final class Shift: @unchecked Sendable {
        private let lock = NSLock(); private var v = 0.0
        var by: Double { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
    }

    init(_ lang: String, onHeard: @escaping (Heard) -> Void, onError: @escaping (Error) -> Void) async throws {
        let e = try await Engine.make(lang, live: true)
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [e.module]) else { throw KashaError(code: "language") }
        self.lang = lang; format = f
        let (stream, c) = AsyncStream<AnalyzerInput>.makeStream()
        input = c
        analyzer = SpeechAnalyzer(modules: [e.module], options: .init(priority: .userInitiated, modelRetention: .whileInUse))
        reader = Task { [shift] in
            do { try await e.results { h in onHeard(Heard(text: h.text, start: h.start + shift.by, length: h.length, final: h.final)) } } catch { onError(error) }
        }
        try await analyzer.start(inputSequence: stream)
    }

    var sound: AVAudioFormat { format }
    func begin(at t: Double) { shift.by = t }
    func hear(_ b: AVAudioPCMBuffer) {
        fed = true
        guard b.format != format else { input.yield(AnalyzerInput(buffer: b)); return }
        if converter?.inputFormat != b.format { converter = AVAudioConverter(from: b.format, to: format); converter?.primeMethod = .none }
        guard let c = converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 32) else { return }
        var given = false
        c.convert(to: out, error: nil) { _, s in if given { s.pointee = .noDataNow; return nil }; given = true; s.pointee = .haveData; return b }
        if out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
    }
    /// Writes down what is still in flight, then lets the recogniser go.
    func finish() async {
        input.finish()
        // A recogniser that has not heard a single sound never closes its results, so it is let go at once. The same way out guards against any other stall.
        let r = reader, wait = fed ? 8.0 : 0
        let limit = Task { [analyzer] in try await Task.sleep(for: .seconds(wait)); await analyzer.cancelAndFinishNow(); r?.cancel() }
        if fed { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
        await r?.value; limit.cancel()
    }
}

/// One side of the conversation: converts, stores and recognises its audio.
final class Channel {
    let who: String
    var onHeard: ((Heard, String) -> Void)?
    var onError: ((Error) -> Void)?
    private(set) var level: Float = 0, peak: Float = 0, lang = ""
    private let time: () -> Double
    private let queue: DispatchQueue
    private var ear: Ear?, closed = false
    private var format: AVAudioFormat!, converter: AVAudioConverter?, file: AVAudioFile?, fed = 0.0

    init(_ who: String, time: @escaping () -> Double) { self.who = who; self.time = time; queue = DispatchQueue(label: "kasha." + who) }

    private func listen(_ l: String) async throws -> Ear {
        try await Ear(l, onHeard: { [weak self] h in self?.onHeard?(h, l) }, onError: { [weak self] e in self?.onError?(e) })
    }

    func start(lang l: String, audio: URL?) async throws {
        let e = try await listen(l), f = e.sound
        format = f; lang = l
        // ADTS stays playable if the app is killed mid-meeting; an m4a would not.
        if let u = audio {
            file = try? AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: f.sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32000],
                                    commonFormat: f.commonFormat, interleaved: f.isInterleaved)
        }
        ear = e
    }

    /// Another language from this moment on. The new recogniser is ready before the old one lets go, so no sound falls between them.
    func retune(_ l: String) async throws {
        let next = try await listen(l)
        let old: Ear? = await withCheckedContinuation { k in queue.async { [self] in
            guard !closed else { k.resume(returning: next); return }
            next.begin(at: fed); let was = ear; ear = next; lang = l; k.resume(returning: was)
        } }
        await old?.finish()
    }

    func feed(_ b: AVAudioPCMBuffer) {
        queue.async { [self] in
            guard let out = convert(b) else { return }
            // Fill gaps (late start, device switch) with silence so both sides share one clock.
            let gap = time() - fed - Double(out.frameLength) / format.sampleRate
            if gap > 0.7, let s = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(min(gap, 30) * format.sampleRate)) {
                s.frameLength = s.frameCapacity
                for x in UnsafeMutableAudioBufferListPointer(s.mutableAudioBufferList) { memset(x.mData!, 0, Int(x.mDataByteSize)) }
                push(s)
            }
            push(out)
        }
    }

    /// A second of silence, so the last phrase is finished when a side is switched off.
    func finishPhrase() {
        queue.async { [self] in
            guard format != nil, let s = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(1.2 * format.sampleRate)) else { return }
            s.frameLength = s.frameCapacity
            for x in UnsafeMutableAudioBufferListPointer(s.mutableAudioBufferList) { memset(x.mData!, 0, Int(x.mDataByteSize)) }
            push(s); level = 0
        }
    }

    private func push(_ b: AVAudioPCMBuffer) {
        fed += Double(b.frameLength) / format.sampleRate
        try? file?.write(from: b)
        ear?.hear(b)
    }

    private func convert(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter == nil || converter!.inputFormat != b.format {
            converter = AVAudioConverter(from: b.format, to: format)
            converter?.primeMethod = .none
            if b.format.channelCount == 2 { converter?.downmix = true }   // otherwise only the left channel is kept
        }
        guard let c = converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 32) else { return nil }
        var given = false
        c.convert(to: out, error: nil) { _, s in
            if given { s.pointee = .noDataNow; return nil }
            given = true; s.pointee = .haveData; return b
        }
        guard out.frameLength > 0 else { return nil }
        var m: Float = 0
        let n = Int(out.frameLength)
        if let p = out.int16ChannelData?[0] { for i in stride(from: 0, to: n, by: 4) { m = max(m, abs(Float(p[i])) / 32768) } }
        else if let p = out.floatChannelData?[0] { for i in stride(from: 0, to: n, by: 4) { m = max(m, abs(p[i])) } }
        level = max(m, level * 0.8); peak = max(peak, m)
        return out
    }

    func stop() async {
        let last: Ear? = await withCheckedContinuation { k in queue.async { [self] in closed = true; let e = ear; ear = nil; k.resume(returning: e) } }
        await last?.finish()
        queue.sync { file = nil }
    }
}

@MainActor final class Translator {
    private var session: TranslationSession?, quick: TranslationSession?, busy = false
    private var tail: Task<Void, Never>?

    static func pair(_ a: String, _ b: String) -> (Locale.Language, Locale.Language) { (Locale(identifier: a).language, Locale(identifier: b).language) }
    static func needed(_ a: String, _ b: String) -> Bool { !b.isEmpty && Locale(identifier: a).language.languageCode != Locale(identifier: b).language.languageCode }

    /// macOS keeps British or Australian English apart from English, so a missing regional pair falls back to the plain language when that one is here.
    private static func find(_ a: String, _ b: String) async -> (Locale.Language, Locale.Language, LanguageAvailability.Status) {
        let (s, t) = pair(a, b), here = await LanguageAvailability().status(from: s, to: t)
        if here != .installed, let c = s.languageCode {
            let plain = Locale.Language(languageCode: c)
            if await LanguageAvailability().status(from: plain, to: t) == .installed { return (plain, t, .installed) }
        }
        return (s, t, here)
    }

    static func status(_ a: String, _ b: String) async -> String {
        guard needed(a, b) else { return "off" }
        switch await find(a, b).2 {
        case .installed: return "ready"
        case .supported: return "download"
        default: return "unsupported"
        }
    }

    init?(_ a: String, _ b: String) async {
        guard Translator.needed(a, b) else { return nil }
        let (s, t, state) = await Translator.find(a, b)
        guard state == .installed else { return nil }
        session = TranslationSession(installedSource: s, target: t)
        quick = TranslationSession(installedSource: s, target: t)
    }

    /// Finished phrases, strictly in order.
    func translate(_ text: String, _ done: @escaping @MainActor (String?) -> Void) {
        let before = tail
        tail = Task { @MainActor in
            await before?.value
            done(try? await self.session?.translate(text).targetText)
        }
    }
    func drain() async { await tail?.value }

    /// Unfinished phrase: skip if the previous one is still being translated, the next update will catch up.
    func preview(_ text: String, _ done: @escaping @MainActor (String) -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            if let r = try? await self.quick?.translate(text).targetText { done(r) }
            self.busy = false
        }
    }
}
