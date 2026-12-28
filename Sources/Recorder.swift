import AVFoundation
import AppKit

@MainActor final class Recorder {
    enum Source { case live(mic: Bool, system: Bool), files(them: String?, me: String?) }

    private(set) var meeting: Meeting?
    var emit: (String, [String: Any]) -> Void = { _, _ in }
    private var channels: [Channel] = [], mic: Microphone?, system: SystemAudio?, feeds: [String: FileFeed] = [:]
    /// Whose sound "them" is: a bundle id, "" for the whole Mac, or TabAudio.id for one Chrome tab.
    private(set) var app = ""
    private var keep = false, files: (them: String?, me: String?)?, opened: [String: Double] = [:]
    /// Spoken now and translated into. Both can change during the meeting; phrases already on their way keep the language they were heard in.
    private(set) var lang = "", target = ""
    private var translators: [String: Translator] = [:], tuning = false
    private var ticker: Timer?, dirty = false, lastSave = 0.0
    private var retryAt = 0.0, retries = 0
    private var base = 0.0, resumed: Double?, nextId = 1, lastSpeech = 0.0, idleWarned = false, silentWarned = false, activity: NSObjectProtocol?
    private var partial: [String: Heard] = [:]
    private(set) var stopping = false
    static let idleWarn = 600.0, idleStop = 1500.0

    var paused: Bool { meeting != nil && resumed == nil }
    private nonisolated let clockBox = ClockBox()

    /// Meeting time without pauses, readable from the audio threads.
    final class ClockBox: @unchecked Sendable {
        private let lock = NSLock(); private var base = 0.0, from: Double?
        func set(_ b: Double, _ f: Double?) { lock.withLock { base = b; from = f } }
        var now: Double { lock.withLock { base + (from.map { CACurrentMediaTime() - $0 } ?? 0) } }
    }

    func start(_ draft: Meeting, source: Source, keepAudio: Bool) async throws {
        guard meeting == nil else { throw KashaError(code: "busy") }
        var m = draft
        meeting = m
        do {
            lang = m.lang; target = m.target; translators = [:]
            await addTranslator(m.lang, m.target)
            var sides: [String] = []
            switch source {
            case .live(let useMic, let useSystem):
                if useMic {
                    guard await AVCaptureDevice.requestAccess(for: .audio) else { throw KashaError(code: "mic-denied") }
                    sides.append("me")
                }
                if useSystem { sides.append("them") }
            case .files(let t, let me):
                if t != nil { sides.append("them") }
                if me != nil { sides.append("me") }
            }
            guard !sides.isEmpty else { throw KashaError(code: "no-source") }
            m.started = Date().timeIntervalSince1970
            m.audio = keepAudio ? sides.map { $0 + ".aac" } : []
            try Store.save(m)
            keep = keepAudio; opened = [:]
            if case .files(let t, let me) = source { files = (t, me) } else { files = nil }
            for s in sides { try await addChannel(s) }
            meeting = m; base = 0; nextId = 1; lastSpeech = 0; idleWarned = false; silentWarned = false; partial = [:]; retryAt = 8; retries = 0
            for s in sides { try open(s) }
        } catch {
            closeSources()
            for c in channels { await c.stop() }
            channels = []; meeting = nil; clockBox.set(0, nil)
            if m.segments.isEmpty, Store.valid(m.id) { try? FileManager.default.trashItem(at: Store.dir(m.id), resultingItemURL: nil) }
            throw error
        }
        run(true)
        activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated], reason: "Recording a meeting")
        ticker = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { _ in Task { @MainActor [weak self] in self?.tick() } }
    }

    private func addTranslator(_ l: String, _ t: String) async {
        if translators[l + ">" + t] == nil, Translator.needed(l, t), let x = await Translator(l, t) { translators[l + ">" + t] = x }
    }

    /// Another meeting language or translation from now on, without stopping the recording.
    func tune(_ l: String, _ t: String) async throws {
        guard meeting != nil, !stopping else { return }
        guard !tuning else { throw KashaError(code: "tuning") }
        tuning = true; defer { tuning = false }
        let was = lang
        await addTranslator(l, t)
        lang = l
        do {
            // A side switched on meanwhile starts in the language set above, so look again until all agree.
            while !stopping, let c = channels.first(where: { $0.lang != l }) { try await c.retune(l) }
        } catch {
            lang = was
            for c in channels where c.lang != was { try? await c.retune(was) }
            throw error
        }
        guard meeting != nil else { return }
        target = t
        if meeting!.segments.isEmpty { meeting!.lang = l }
        if meeting!.segments.isEmpty || meeting!.target.isEmpty { meeting!.target = t }
        dirty = true
    }

    private func addChannel(_ s: String) async throws {
        guard let m = meeting else { return }
        let box = clockBox
        let c = Channel(s, time: { box.now })
        c.onHeard = { h, l in Task { @MainActor [weak self] in self?.heard(s, h, l) } }
        c.onError = { e in Task { @MainActor [weak self] in self?.emit("error", ["code": "speech", "detail": "\(e)"]) } }
        channels.append(c)
        do { try await c.start(lang: lang, audio: keep ? Store.dir(m.id).appendingPathComponent(s + ".aac") : nil) }
        catch { channels.removeAll { $0 === c }; await c.stop(); throw error }
    }

    /// Connects the device (or the test file) of one side.
    private func open(_ who: String) throws {
        guard let c = channels.first(where: { $0.who == who }) else { return }
        // Buffers that arrive while paused are dropped here, so the clock and the audio stop together.
        let sink: (AVAudioPCMBuffer) -> Void = { [gate] b in if gate.open { c.feed(b) } }
        if let f = files {
            if let p = who == "me" ? f.me : f.them { let x = try FileFeed(p); x.onBuffer = sink; feeds[who] = x; x.start() }
        } else if who == "them", app == TabAudio.id { TabAudio.shared.onBuffer = sink }
        else if who == "them" { let s = SystemAudio(app: app); s.onBuffer = sink; try s.start(); system = s }
        else { let m = Microphone(); m.onBuffer = sink; try m.start(); mic = m }
        opened[who] = clockBox.now
    }

    private func close(_ who: String) {
        opened[who] = nil
        feeds[who]?.stop(); feeds[who] = nil
        if who == "them" { system?.stop(); system = nil; TabAudio.shared.onBuffer = nil } else { mic?.stop(); mic = nil }
    }

    /// The switches on the recorder: turn one side off or on without stopping the meeting. Off really releases the device.
    func setSource(_ who: String, _ on: Bool) async throws {
        guard ["me", "them"].contains(who), let m = meeting, !stopping, switching == nil else { return }
        switching = who; defer { switching = nil }
        if !on {
            guard opened[who] != nil else { return }
            close(who); channels.first { $0.who == who }?.finishPhrase(); return
        }
        guard opened[who] == nil else { return }
        if who == "me", files == nil { guard await AVCaptureDevice.requestAccess(for: .audio) else { throw KashaError(code: "mic-denied") } }
        guard meeting?.id == m.id, !stopping else { return }
        if !channels.contains(where: { $0.who == who }) {
            try await addChannel(who)
            guard meeting?.id == m.id, !stopping else { if let c = channels.first(where: { $0.who == who }), meeting == nil { await c.stop() }; return }
            if keep, !meeting!.audio.contains(who + ".aac") { meeting!.audio.append(who + ".aac"); dirty = true }
        }
        try open(who)
    }
    private var switching: String?

    /// Listen to another app, also in the middle of a recording.
    func setApp(_ id: String) throws {
        guard id != app else { return }
        app = id; silentWarned = false; retryAt = clockBox.now + 8; retries = 0
        guard meeting != nil, !stopping, files == nil, opened["them"] != nil else { return }
        close("them"); try open("them")
    }

    private func closeSources() { gate.open = false; close("me"); close("them") }

    final class Gate: @unchecked Sendable {
        private let lock = NSLock(); private var v = false
        var open: Bool { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
    }
    private let gate = Gate()

    private func run(_ on: Bool) {
        if on { resumed = CACurrentMediaTime() } else { base = clockBox.now; resumed = nil }
        clockBox.set(base, resumed)
        gate.open = on
    }

    func setPaused(_ p: Bool) {
        guard meeting != nil, p != paused, !stopping else { return }
        run(!p)
        lastSpeech = clockBox.now; idleWarned = false
        emit("paused", ["on": p])
        if p { persist() }
    }

    private func tick() {
        guard meeting != nil, !stopping else { return }
        let now = clockBox.now
        meeting!.duration = now
        var l: [String: Any] = ["t": now]
        for c in channels { l[c.who] = paused || opened[c.who] == nil ? 0 : Double(c.level) }
        emit("tick", l)
        // A capture opened before the person pressed Allow may stay mute for good. While there is perfect silence, open it again.
        if !paused, files == nil, app != TabAudio.id, switching == nil, retries < 6, now > retryAt, let since = opened["them"], channels.first(where: { $0.who == "them" })?.peak == 0 {
            retries += 1; retryAt = now + (retries < 3 ? 8 : 30)
            close("them"); try? open("them"); opened["them"] = since
        }
        // Without permission macOS hands over perfect silence instead of an error.
        if !silentWarned, let since = opened["them"], now - since > 20, let c = channels.first(where: { $0.who == "them" }), c.peak == 0 { silentWarned = true; emit("silent", [:]) }
        if !paused {
            if now - lastSpeech > Recorder.idleWarn, !idleWarned { idleWarned = true; emit("idle", ["minutes": Int(Recorder.idleWarn / 60)]) }
            if now - lastSpeech > Recorder.idleStop { Task { _ = await stop(); emit("autostopped", [:]) }; return }
        }
        if dirty, now - lastSave > 4 { lastSave = now; persist() }
    }

    private func persist() { if let m = meeting { do { try Store.save(m); dirty = false } catch { emit("error", ["code": "disk", "detail": error.localizedDescription]) } } }

    private func heard(_ who: String, _ h: Heard, _ l: String) {
        guard meeting != nil else { return }
        let translator = translators[l + ">" + target]
        if h.text.isEmpty { if h.final { partial[who] = nil; emit("partial", ["who": who, "text": ""]) }; return }
        lastSpeech = clockBox.now; idleWarned = false
        if !h.final {
            partial[who] = h
            if who == "me", echo(h, final: false) { emit("partial", ["who": who, "text": ""]); return }
            emit("partial", ["who": who, "text": h.text, "t": h.start])
            translator?.preview(h.text) { [weak self] tr in
                guard let self, let p = self.partial[who], p.start == h.start || p.text.hasPrefix(String(h.text.prefix(12))) else { return }
                self.emit("partialTr", ["who": who, "text": tr])
            }
            return
        }
        partial[who] = nil
        if who == "me", echo(h, final: true) { emit("partial", ["who": who, "text": ""]); return }
        if who == "them" {
            // The microphone may have finished the same phrase first.
            let said = meeting!.segments.suffix(12).filter { $0.who == "them" }.map { Heard(text: $0.text, start: $0.t, length: $0.d, final: true) } + [h]
            let gone = meeting!.segments.suffix(12).filter { $0.who == "me" && Recorder.repeats(Heard(text: $0.text, start: $0.t, length: $0.d, final: true), said) }.map(\.id)
            if !gone.isEmpty { meeting!.segments.removeAll { gone.contains($0.id) }; emit("removed", ["ids": gone]) }
        }
        let s = Segment(id: nextId, who: who, t: h.start, d: h.length, text: h.text, tr: nil, lang: l == meeting!.lang ? nil : l)
        nextId += 1
        let at = meeting!.segments.lastIndex { $0.t <= s.t }.map { $0 + 1 } ?? 0
        meeting!.segments.insert(s, at: at)
        dirty = true
        emit("segment", ["who": who, "id": s.id, "t": s.t, "d": s.d, "text": s.text, "lang": l])
        translator?.translate(s.text) { [weak self] tr in
            guard let self, let tr, let i = self.meeting?.segments.firstIndex(where: { $0.id == s.id }) else { return }
            self.meeting!.segments[i].tr = tr; self.dirty = true
            self.emit("translated", ["id": s.id, "tr": tr])
        }
    }

    /// Without headphones the microphone hears the other side too. Drop those phrases from "me".
    private func echo(_ h: Heard, final: Bool) -> Bool {
        var them = (meeting?.segments.suffix(12) ?? []).filter { $0.who == "them" }.map { Heard(text: $0.text, start: $0.t, length: $0.d, final: true) }
        if let p = partial["them"] { them.append(p) }
        return Recorder.repeats(h, them)
    }

    /// `a` (from the microphone) repeats what the others said at the same time, however their words were cut into phrases.
    nonisolated static func repeats(_ a: Heard, _ them: [Heard]) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }
        let x = words(a.text)
        // A short "yeah" is only an echo when the same short words sound at the same moment.
        let slack = x.count < 3 ? 0.4 : 2.5
        let near = them.filter { a.start < $0.start + $0.length + slack && $0.start < a.start + a.length + slack }
        let y = Set(near.flatMap { words($0.text) })
        guard !x.isEmpty, !y.isEmpty else { return false }
        let share = Double(x.filter { y.contains($0) }.count) / Double(x.count)
        return x.count < 3 ? share == 1 : share >= 0.7
    }

    func edit(_ f: (inout Meeting) -> Void) { if meeting != nil { f(&meeting!); dirty = true } }

    func stop() async -> Meeting? {
        guard meeting != nil, !stopping else { return nil }
        stopping = true
        emit("stopping", [:])
        run(false)
        ticker?.invalidate(); ticker = nil
        closeSources()
        for c in channels { await c.stop() }
        // Results hop to the main actor in their own tasks: let them land, then finish the translations.
        for _ in 0..<5 { await Task.yield(); try? await Task.sleep(for: .milliseconds(40)) }
        for t in translators.values { await t.drain() }
        meeting!.status = "done"
        meeting!.duration = clockBox.now
        persist()
        meeting!.audio = await AudioFiles.settle(meeting!)
        persist()
        let m = meeting
        channels = []; translators = [:]; meeting = nil; stopping = false; base = 0; clockBox.set(0, nil)
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
        return m
    }

    /// The app is closing: keep everything already heard.
    func emergencySave() { if meeting != nil { meeting!.status = "done"; meeting!.duration = clockBox.now; try? Store.save(meeting!) } }
}

/// While recording, audio goes into .aac, which survives a crash but has no index, so jumping to a minute is imprecise.
/// Afterwards the same data is moved into .m4a without re-encoding.
enum AudioFiles {
    static func settle(_ m: Meeting) async -> [String] {
        var out: [String] = []
        for name in m.audio {
            let from = Store.dir(m.id).appendingPathComponent(name), to = from.deletingPathExtension().appendingPathExtension("m4a")
            guard name.hasSuffix(".aac") else { out.append(name); continue }
            let asset = AVURLAsset(url: from, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            if let e = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough), (try? await e.export(to: to, as: .m4a)) != nil {
                try? FileManager.default.removeItem(at: from); out.append(to.lastPathComponent)
            } else { out.append(name) }
        }
        return out
    }
}

/// Turns an existing recording into a meeting, much faster than real time.
@MainActor enum Importer {
    static func run(_ url: URL, lang: String, target: String, progress: @escaping @MainActor (Double) -> Void) async throws -> Meeting {
        let source = Importer.readable(url)
        guard let f = try? AVAudioFile(forReading: source) else { throw KashaError(code: "file") }
        let total = Double(f.length) / f.processingFormat.sampleRate
        let e = try await Engine.make(lang, live: false)
        let a = SpeechAnalyzer(modules: [e.module])
        let list = Collected()
        let reader = Task { try await e.results { h in
            guard h.final, !h.text.isEmpty else { return }
            await MainActor.run { list.segments.append(Segment(id: list.segments.count + 1, who: "them", t: h.start, d: h.length, text: h.text, tr: nil)); progress(min(1, h.start / max(1, total))) }
        } }
        if let end = try await a.analyzeSequence(from: f) { try await a.finalizeAndFinish(through: end) } else { await a.cancelAndFinishNow() }
        try await reader.value
        let title = url.deletingPathExtension().lastPathComponent
        let made = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        var m = Meeting(id: Store.newId(title, made), title: title, lang: lang, target: target, started: made.timeIntervalSince1970)
        m.segments = list.segments; m.duration = total; m.status = "done"; m.importedFrom = url.path
        if Translator.needed(lang, target), let t = await Translator(lang, target) {
            for i in m.segments.indices { t.translate(m.segments[i].text) { m.segments[i].tr = $0 } }
            await t.drain()
        }
        try Store.save(m)
        return m
    }
    /// Messengers often save .m4a under the name .ogg, and macOS believes the name. Look inside and open such a file through a correctly named link.
    static func readable(_ url: URL) -> URL {
        guard let h = try? FileHandle(forReadingFrom: url), let d = try? h.read(upToCount: 12), d.count == 12 else { return url }
        try? h.close()
        func has(_ s: String, _ at: Int) -> Bool { d[at..<at + s.utf8.count].elementsEqual(s.utf8) }
        let real = has("ftyp", 4) ? "m4a" : has("OggS", 0) ? "ogg" : has("RIFF", 0) ? "wav" : has("fLaC", 0) ? "flac" : has("caff", 0) ? "caf" : has("ID3", 0) || (d[0] == 0xFF && d[1] & 0xE6 == 0xE2) ? "mp3" : ""
        let ext = url.pathExtension.lowercased()
        guard !real.isEmpty, ext != real, !(real == "m4a" && ["mp4", "mov", "m4v", "m4b", "3gp"].contains(ext)) else { return url }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kasha-" + UUID().uuidString)
        let link = dir.appendingPathComponent("audio." + real)
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url); return link } catch { return url }
    }
    final class Collected { var segments: [Segment] = [] }
}
import Speech
