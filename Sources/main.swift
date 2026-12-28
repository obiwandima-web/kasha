import AppKit

// Kasha --selftest them.wav [me.wav|-] [lang] [target] [seconds]: the whole pipeline without devices, prints the meeting.
let args = CommandLine.arguments
MainActor.assumeIsolated {
    if let i = args.firstIndex(of: "--selftest") {
        func a(_ n: Int, _ d: String) -> String { args.count > i + n ? args[i + n] : d }
        Task { @MainActor in
            let r = Recorder(), t0 = Date()
            var firstPartial: Double?, firstTr: Double?
            r.emit = { n, p in
                if n == "partial", firstPartial == nil, (p["text"] as? String)?.isEmpty == false { firstPartial = Date().timeIntervalSince(t0) }
                if n == "partialTr", firstTr == nil { firstTr = Date().timeIntervalSince(t0) }
                if n == "error" || n == "removed" { print(n, p) }
            }
            let me = a(2, "-"), m = Meeting(id: Store.newId("selftest", Date()), title: "selftest", lang: a(3, "en-US"), target: a(4, "ru"), started: 0)
            print("translation:", await Translator.status(m.lang, m.target), "ai:", Brain.state)
            do {
                try await Engine.install(m.lang) { _ in }
                try await r.start(m, source: .files(them: a(1, ""), me: me == "-" ? nil : me), keepAudio: true)
                let total = Double(a(5, "20"))!
                if args.contains("--switch") {   // "me" joins late, "them" is off for the middle third
                    try await Task.sleep(for: .seconds(total / 3)); try await r.setSource("them", false); print("them off", r.meeting!.duration)
                    try await Task.sleep(for: .seconds(total / 3)); try await r.setSource("them", true); print("them on", r.meeting!.duration)
                    try await Task.sleep(for: .seconds(total / 3))
                } else if let k = args.firstIndex(of: "--tune"), args.count > k + 1 {   // another language for the second half, then back
                    try await Engine.install(args[k + 1], keep: m.lang) { _ in }
                    try await Task.sleep(for: .seconds(total / 2)); var t = Date(); try await r.tune(args[k + 1], m.target); print(String(format: "tuned at %.1f, took %.1fs", r.meeting!.duration, Date().timeIntervalSince(t)))
                    try await Task.sleep(for: .seconds(total / 2)); t = Date(); try await r.tune(m.lang, m.target); print(String(format: "back at %.1f, took %.1fs", r.meeting!.duration, Date().timeIntervalSince(t)))
                    try await Task.sleep(for: .seconds(total / 2))
                } else { try await Task.sleep(for: .seconds(total)) }
                let t1 = Date(), out = await r.stop()!
                print(String(format: "first words %.1fs, first translation %.1fs, stop took %.1fs", firstPartial ?? -1, firstTr ?? -1, Date().timeIntervalSince(t1)))
                print(Store.markdown(out, translation: true)); print("saved:", Store.dir(out.id).path)
            } catch { print("FAILED", error); exit(1) }
            exit(0)
        }
        RunLoop.main.run()
    }
    // Kasha --selftest-import file [lang] [target]
    if let i = args.firstIndex(of: "--selftest-import"), args.count > i + 1 {
        Task { @MainActor in
            do {
                let lang = args.count > i + 2 ? args[i + 2] : "en-US", t0 = Date()
                try await Engine.install(lang) { _ in }
                let m = try await Importer.run(URL(fileURLWithPath: args[i + 1]), lang: lang, target: args.count > i + 3 ? args[i + 3] : "") { _ in }
                print(String(format: "%d phrases, %.0fs of audio in %.1fs", m.segments.count, m.duration, Date().timeIntervalSince(t0)))
                m.segments.prefix(8).forEach { print(clock($0.t), $0.text) }
            } catch { print("FAILED", error); exit(1) }
            exit(0)
        }
        RunLoop.main.run()
    }
    let app = NSApplication.shared, d = App()
    app.setActivationPolicy(.regular)
    app.delegate = d
    withExtendedLifetime(d) { app.run() }
}
