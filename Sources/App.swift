import AppKit
import AVFoundation
import SwiftUI
import Translation
import UniformTypeIdentifiers
import WebKit

/// Lives invisibly in the window: macOS only offers the translation download from a SwiftUI view.
@MainActor final class PackModel: ObservableObject { @Published var config: TranslationSession.Configuration?; var done: ((Bool) -> Void)? }
struct PackView: View {
    @ObservedObject var model: PackModel
    var body: some View {
        Color.clear.frame(width: 1, height: 1).translationTask(model.config) { s in
            var ok = true
            do { try await s.prepareTranslation() } catch { ok = false }
            model.done?(ok); model.done = nil
        }
    }
}

/// The strip above the screen: the page would swallow the mouse, so this view lets the window be dragged by it.
final class Grip: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { window?.performMiniaturize(nil) } else { window?.performDrag(with: e) } }
}

@MainActor final class Player {
    private var players: [AVAudioPlayer] = [], timer: Timer?
    var tick: (Double?) -> Void = { _ in }
    func play(_ m: Meeting, at t: Double) -> Bool {
        stop()
        let urls = m.importedFrom.map { [Importer.readable(URL(fileURLWithPath: $0))] } ?? m.audio.map { Store.dir(m.id).appendingPathComponent($0) }
        players = urls.compactMap { try? AVAudioPlayer(contentsOf: $0) }
        guard let first = players.first else { return false }
        let at = first.deviceCurrentTime + 0.1
        for p in players { p.currentTime = min(max(0, t), max(0, p.duration - 0.1)); p.play(atTime: at) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in Task { @MainActor [weak self] in
            guard let self, let p = self.players.first(where: { $0.isPlaying }) else { self?.stop(); return }
            self.tick(p.currentTime)
        } }
        return true
    }
    func stop() { timer?.invalidate(); timer = nil; players.forEach { $0.stop() }; if !players.isEmpty { players = []; tick(nil) } }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    let recorder = Recorder(), player = Player(), pack = PackModel()
    var window: NSWindow!, web: WKWebView!, loaded = false

    func applicationDidFinishLaunching(_ n: Notification) {
        Store.recover()
        menu()
        let c = WKWebViewConfiguration()
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "kasha")
        web = WKWebView(frame: .zero, configuration: c)
        web.navigationDelegate = self
        web.underPageBackgroundColor = .clear
        web.setValue(false, forKey: "drawsBackground")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 740), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Kasha"
        // The window is the recorder itself: no title bar, clear corners, buttons sit on the body.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.isOpaque = false
        window.backgroundColor = .clear
        window.collectionBehavior = [.fullScreenNone, .managed]
        window.minSize = NSSize(width: 340, height: 560)
        window.maxSize = NSSize(width: 640, height: 1600)
        window.isReleasedWhenClosed = false
        window.delegate = self
        let box = NSView()
        let helper = NSHostingView(rootView: PackView(model: pack)), grip = Grip()
        for v in [web!, helper, grip] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(v) }
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: box.topAnchor), web.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: box.leadingAnchor), web.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            grip.topAnchor.constraint(equalTo: box.topAnchor), grip.heightAnchor.constraint(equalToConstant: 30),
            grip.leadingAnchor.constraint(equalTo: box.leadingAnchor), grip.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            helper.topAnchor.constraint(equalTo: box.topAnchor), helper.centerXAnchor.constraint(equalTo: box.centerXAnchor),
        ])
        window.contentView = box
        let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame, h = min(820, v.height - 16)
        window.setFrame(NSRect(x: v.maxX - 380 - 20, y: v.midY - h / 2, width: 380, height: h), display: false)
        window.setFrameAutosaveName("recorder-380")
        let ui = Bundle.main.resourceURL!.appendingPathComponent("ui")
        web.loadFileURL(ui.appendingPathComponent("index.html"), allowingReadAccessTo: ui)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        recorder.emit = { [weak self] n, p in self?.send(n, p) }
        TabAudio.shared.onChange = { [weak self] t in MainActor.assumeIsolated { self?.send("tab", ["title": t as Any? ?? NSNull()]) } }
        try? TabAudio.unpack(force: false); TabAudio.shared.start()
        player.tick = { [weak self] t in self?.send("playing", ["t": t ?? -1]) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.recorder.setPaused(true) }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 { snapshot(CommandLine.arguments[i + 1]) }
        if let i = CommandLine.arguments.firstIndex(of: "--selftest-app"), CommandLine.arguments.count > i + 1 { selftest(CommandLine.arguments[i + 1]) }
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { window.makeKeyAndOrderFront(nil); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { recorder.meeting == nil }
    func applicationWillTerminate(_ n: Notification) { recorder.emergencySave() }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard recorder.meeting != nil else { return .terminateNow }
        Task { _ = await recorder.stop(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    private func snapshot(_ path: String) {
        Task {
            try? await Task.sleep(for: .seconds(2))
            if let i = try? await web.takeSnapshot(configuration: nil), let t = i.tiffRepresentation, let b = NSBitmapImageRep(data: t) {
                try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }

    private func menu() {
        let ru = Settings.shared.ui == "ru", bar = NSMenu()
        func sub(_ title: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags)]) {
            let m = NSMenu(title: title)
            for (t, s, k, f) in items { if t == "-" { m.addItem(.separator()) } else { let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = f; m.addItem(i) } }
            let i = NSMenuItem(); i.submenu = m; bar.addItem(i)
        }
        sub("Kasha", [(ru ? "О программе Kasha" : "About Kasha", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []), ("-", #selector(NSApplication.hide(_:)), "", []),
                      (ru ? "Скрыть" : "Hide", #selector(NSApplication.hide(_:)), "h", .command), (ru ? "Завершить" : "Quit", #selector(NSApplication.terminate(_:)), "q", .command)])
        sub(ru ? "Правка" : "Edit", [(ru ? "Отменить" : "Undo", Selector(("undo:")), "z", .command), (ru ? "Повторить" : "Redo", Selector(("redo:")), "z", [.command, .shift]), ("-", #selector(NSText.cut(_:)), "", []),
                      (ru ? "Вырезать" : "Cut", #selector(NSText.cut(_:)), "x", .command), (ru ? "Копировать" : "Copy", #selector(NSText.copy(_:)), "c", .command),
                      (ru ? "Вставить" : "Paste", #selector(NSText.paste(_:)), "v", .command), (ru ? "Выбрать всё" : "Select All", #selector(NSText.selectAll(_:)), "a", .command)])
        func act(_ title: String, _ items: [(String, Any, String)]) {
            let m = NSMenu(title: title)
            for (t, k, key) in items { if t == "-" { m.addItem(.separator()); continue }; let i = NSMenuItem(title: t, action: #selector(shortcut(_:)), keyEquivalent: key); i.target = self; i.representedObject = k; m.addItem(i) }
            let i = NSMenuItem(); i.submenu = m; bar.addItem(i)
        }
        act(ru ? "Запись" : "Recording", [(ru ? "Начать или завершить" : "Start or finish", "record", "r"), (ru ? "Пауза" : "Pause", "pause", "p"), (ru ? "Отметить важное" : "Mark as important", "star", "d"), ("-", "", ""), (ru ? "Предыдущий язык встречи" : "Previous meeting language", "lang", "l")])
        act(ru ? "Вид" : "View", [(ru ? "Крупнее" : "Larger text", "bigger", "+"), (ru ? "Мельче" : "Smaller text", "smaller", "-"), (ru ? "Обычный размер" : "Default size", "normal", "0"), ("-", "", ""),
                                  (ru ? "Больше места тексту" : "More room for text", "read", "e"), (ru ? "Поверх окон" : "Keep on top", "pin", "t"), (ru ? "Найти" : "Find", "find", "f"), ("-", "", ""),
                                  (ru ? "Первая вкладка" : "First tab", 1, "1"), (ru ? "Вторая вкладка" : "Second tab", 2, "2"), (ru ? "Третья вкладка" : "Third tab", 3, "3")])
        sub(ru ? "Окно" : "Window", [(ru ? "Свернуть" : "Minimize", #selector(NSWindow.performMiniaturize(_:)), "", []), (ru ? "Закрыть" : "Close", #selector(NSWindow.performClose(_:)), "w", .command)])
        act(ru ? "Справка" : "Help", [(ru ? "Показать подсказки" : "Show the tour", "tour", "")])
        NSApp.mainMenu = bar
    }

    @objc func shortcut(_ i: NSMenuItem) { if let k = i.representedObject { send("menu", ["k": k]) } }

    // MARK: page <-> app

    func send(_ name: String, _ payload: [String: Any]) {
        guard loaded, let d = try? JSONSerialization.data(withJSONObject: [name, payload]), let s = String(data: d, encoding: .utf8) else { return }
        web.evaluateJavaScript("kashaEvent(...\(s))") { _, _ in }
    }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.request.url?.isFileURL == true ? .allow : .cancel }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let b = message.body as? [String: Any], let cmd = b["cmd"] as? String else { return (nil, "bad-call") }
        do { return (try await handle(cmd, b), nil) }
        catch let e as KashaError { return (nil, e.code) }
        catch { return (nil, "error: " + error.localizedDescription) }
    }

    private func json<T: Encodable>(_ v: T) throws -> Any { try JSONSerialization.jsonObject(with: JSONEncoder().encode(v)) }

    private func find(_ b: [String: Any]) throws -> Meeting {
        guard let id = b["id"] as? String else { throw KashaError(code: "not-found") }
        if let m = recorder.meeting, m.id == id { return m }
        guard Store.valid(id), let m = Store.load(id) else { throw KashaError(code: "not-found") }
        return m
    }

    private func list(_ q: String) -> [[String: Any]] {
        let words = q.lowercased().split(separator: " ")
        return Store.all().compactMap { m in
            var hit: String?
            if !words.isEmpty {
                func has(_ s: String) -> Bool { let l = s.lowercased(); return words.allSatisfy { l.contains($0) } }
                hit = m.notes.first { has($0.text) }?.text ?? m.segments.first { has($0.text) || has($0.tr ?? "") }.map { s in has(s.text) ? s.text : s.tr ?? "" }
                if hit == nil, !has(m.title), !has(m.goal) { return nil }
            }
            return ["id": m.id, "title": m.title, "started": m.started, "duration": m.duration, "status": m.status, "lang": m.lang, "target": m.target,
                    "notes": m.notes.count, "imported": m.importedFrom != nil, "hit": hit ?? "", "first": m.segments.first?.text ?? ""]
        }
    }

    static let sites = ["claude": URL(string: "https://claude.ai/new")!, "chatgpt": URL(string: "https://chatgpt.com/")!]
    /// ChatGPT for Mac exists under two ids: the current app and the older "Classic". The one already open wins, then the current one.
    static func chatApp(_ to: String) -> URL? {
        let ids = to == "claude" ? ["com.anthropic.claudefordesktop"] : ["com.openai.codex", "com.openai.chat"]
        let found = ids.compactMap { id in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { (id, $0) } }
            .filter { to == "claude" || $0.1.lastPathComponent.hasPrefix("ChatGPT") }
        return (found.first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.0).isEmpty } ?? found.first)?.1
    }

    /// The meeting as one file for a chat. It lives in the meeting's own folder and goes to the Trash with it.
    static func chatFile(_ m: Meeting, since: Double) throws -> URL {
        let f = Store.dir(m.id).appendingPathComponent(m.id + ".md")
        try Store.markdown(m, translation: false, since: since).write(to: f, atomically: true, encoding: .utf8)
        return f
    }

    /// A link that opens a new chat with the request typed in. Claude takes the file in the same link, ChatGPT gets it opened right after.
    static func chatLink(_ app: String?, prompt: String, file: URL) -> (link: URL, thenFile: Bool)? {
        let ask = String(prompt.drop { $0 == "/" || $0.isWhitespace })
        func q(_ s: String) -> String {
            var free = CharacterSet.alphanumerics; free.formIntersection(CharacterSet(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128))); free.insert(charactersIn: "-._~")
            return s.addingPercentEncoding(withAllowedCharacters: free) ?? ""
        }
        switch app {
        case "com.anthropic.claudefordesktop": return URL(string: "claude://cowork/new?q=\(q(ask))&file=\(q(file.path))").map { ($0, false) }
        case "com.openai.codex": return URL(string: "codex://new?prompt=\(q(ask))").map { ($0, true) }
        default: return nil
        }
    }

    /// Runs a script against the real page and the real store, prints what it returns. Use it with KASHA_HOME set to a scratch folder.
    private func selftest(_ path: String) {
        Task {
            for _ in 0..<150 where !loaded { try? await Task.sleep(for: .milliseconds(200)) }   // the page has asked for its data
            try? await Task.sleep(for: .seconds(1))
            do {
                let r = try await web.callAsyncJavaScript(String(contentsOfFile: path, encoding: .utf8), contentWorld: .page)
                print(r as? String ?? "\(r ?? "nil")")
                for t in ["claude", "chatgpt"] { print("opens", t, App.chatApp(t)?.path ?? "website") }
                for a in CallApp.list() { let id = a["id"] as! String; print("app", a["name"]!, a["installed"] as! Bool ? "" : "(missing)", a["open"] as! Bool ? "open" : "", "sound processes:", AudioProcess.of(id).count) }
                for (n, id) in [("claude", "com.anthropic.claudefordesktop"), ("chatgpt", "com.openai.codex"), ("classic", "com.openai.chat")] {
                    let ask = "Итоги & что дальше? 100% + #1", f = URL(fileURLWithPath: "/tmp/a b/встреча & 1.md"), h = App.chatLink(id, prompt: "/" + ask, file: f)
                    let back = h.flatMap { URLComponents(url: $0.link, resolvingAgainstBaseURL: false)?.queryItems?.compactMap(\.value) }
                    print("handoff", n, h == nil ? "copies the text" : back == (h!.thenFile ? [ask] : [ask, f.path]) ? "link intact" : "LINK CHANGED", h?.thenFile == true ? "then opens the file" : "")
                }
                print("menu", NSApp.mainMenu!.items.compactMap { $0.submenu?.title })
            } catch { print("FAILED", error) }
            if let p = ProcessInfo.processInfo.environment["KASHA_SHOT"] { snapshot(p) } else { NSApp.terminate(nil) }
        }
    }

    private func handle(_ cmd: String, _ b: [String: Any]) async throws -> Any? {
        let s = Settings.shared
        switch cmd {
        case "boot":
            loaded = true
            return ["settings": s.json, "languages": await Engine.languages(), "meetings": list(""), "ai": Brain.state, "folder": Store.root.path, "tab": TabAudio.shared.title as Any? ?? NSNull()] as [String: Any]
        case "settings":
            let was = s.ui; s.set(b["values"] as? [String: Any] ?? [:]); if s.ui != was { menu() }; return s.json
        case "list": return list(b["q"] as? String ?? "")
        case "open": return try json(find(b))
        case "status":
            let l = b["lang"] as? String ?? s.lang, t = b["target"] as? String ?? s.target
            return ["speech": await Engine.ready(l), "translation": await Translator.status(l, t)] as [String: Any]
        case "prepare":
            let l = b["lang"] as? String ?? s.lang, t = b["target"] as? String ?? s.target
            if !(await Engine.ready(l)) { try await Engine.install(l, keep: recorder.meeting == nil ? "" : recorder.lang) { p in Task { @MainActor in self.send("installing", ["p": p]) } } }
            if await Translator.status(l, t) == "download" {
                let (a, z) = Translator.pair(l, t)
                let ok = await withCheckedContinuation { (k: CheckedContinuation<Bool, Never>) in
                    pack.done?(false)
                    pack.done = { k.resume(returning: $0) }
                    let c = TranslationSession.Configuration(source: a, target: z)
                    if pack.config == c { pack.config?.invalidate() } else { pack.config = c }
                }
                if !ok { throw KashaError(code: "translation-pack") }
            }
            return true
        case "start":
            let title = (b["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            var m = Meeting(id: Store.newId(title, Date()), title: title, lang: b["lang"] as? String ?? s.lang, target: b["target"] as? String ?? s.target, started: Date().timeIntervalSince1970)
            m.goal = b["goal"] as? String ?? ""
            m.questions = (b["questions"] as? [String] ?? []).map { Question(text: $0, done: false) }
            player.stop()
            try recorder.setApp(s.from)
            try await recorder.start(m, source: .live(mic: s.mic, system: s.system), keepAudio: s.keepAudio)
            return try json(recorder.meeting)
        case "tune": try await recorder.tune(b["lang"] as? String ?? s.lang, b["target"] as? String ?? ""); return nil
        case "source": try await recorder.setSource(b["who"] as? String ?? "", b["on"] as? Bool ?? true); return nil
        case "apps": return CallApp.list()
        case "tabFolder": try TabAudio.unpack(force: true); NSWorkspace.shared.activateFileViewerSelecting([TabAudio.folder]); return nil
        case "tabPage":
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b["id"] as? String ?? "com.google.Chrome") else { throw KashaError(code: "no-chrome") }
            _ = try await NSWorkspace.shared.open([URL(string: "chrome://extensions/")!], withApplicationAt: app, configuration: .init()); return nil
        case "from": let id = b["id"] as? String ?? ""; s.set(["from": id]); try recorder.setApp(id); return s.json
        case "pause": recorder.setPaused(b["on"] as? Bool ?? true); return nil
        case "stop": return try json(await recorder.stop())
        case "save":
            struct Edit: Decodable { var title: String; var goal: String; var notes: [Note]; var questions: [Question] }
            let e = try JSONDecoder().decode(Edit.self, from: JSONSerialization.data(withJSONObject: b["edit"] ?? [:]))
            func put(_ m: inout Meeting) { m.title = e.title; m.goal = e.goal; m.notes = e.notes; m.questions = e.questions }
            if let id = b["id"] as? String, recorder.meeting?.id == id { recorder.edit(put) } else { var m = try find(b); put(&m); try Store.save(m) }
            return nil
        case "delete":
            let m = try find(b)
            guard recorder.meeting?.id != m.id else { throw KashaError(code: "busy") }
            player.stop()
            try FileManager.default.trashItem(at: Store.dir(m.id), resultingItemURL: nil)
            return nil
        case "import":
            guard recorder.meeting == nil else { throw KashaError(code: "busy") }
            let p = NSOpenPanel(); p.allowedContentTypes = [.audio, .movie]; p.allowsMultipleSelection = false
            guard await p.beginSheetModal(for: window) == .OK, let u = p.url else { return nil }
            send("importing", ["p": 0, "name": u.lastPathComponent])
            return try json(try await Importer.run(u, lang: s.lang, target: s.target) { self.send("importing", ["p": $0, "name": u.lastPathComponent]) })
        case "send":
            let m = try find(b), to = b["to"] as? String ?? "", app = App.chatApp(to)
            let prompt = b["prompt"] as? String ?? "", since = b["since"] as? Double ?? 0, board = NSPasteboard.general
            if let app, let id = Bundle(url: app)?.bundleIdentifier {
                let file = try App.chatFile(m, since: since)
                if let h = App.chatLink(id, prompt: prompt, file: file) {
                    board.clearContents(); board.writeObjects([file as NSURL])   // ⌘V attaches it, should the app not take the file by itself
                    do {
                        _ = try await NSWorkspace.shared.open([h.link], withApplicationAt: app, configuration: .init())
                        if h.thenFile { try await Task.sleep(for: .seconds(1.5)); _ = try await NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init()) }
                    } catch { throw KashaError(code: "chat-app") }
                    return "file"
                }
            }
            board.clearContents(); board.setString(prompt + "\n\n---\n\n" + Store.markdown(m, translation: false, since: since), forType: .string)
            if let app { do { _ = try await NSWorkspace.shared.openApplication(at: app, configuration: .init()) } catch { throw KashaError(code: "chat-app") } }
            else if let web = App.sites[to] { NSWorkspace.shared.open(web) }
            return "copy"
        case "export":
            let m = try find(b), p = NSSavePanel()
            p.nameFieldStringValue = m.id + ".md"
            guard await p.beginSheetModal(for: window) == .OK, let u = p.url else { return false }
            try Store.markdown(m, translation: b["translation"] as? Bool ?? true).write(to: u, atomically: true, encoding: .utf8)
            return true
        case "reveal":
            let m = try find(b); NSWorkspace.shared.activateFileViewerSelecting([Store.dir(m.id).appendingPathComponent("meeting.md")]); return nil
        case "summary": return try await Brain.summary(find(b), since: b["since"] as? Double ?? 0, ui: s.ui)
        case "play": if !player.play(try find(b), at: b["t"] as? Double ?? 0) { throw KashaError(code: "no-audio") }; return nil
        case "stopPlay": player.stop(); return nil
        case "pin": window.level = b["on"] as? Bool == true ? .floating : .normal; return nil
        case "privacy":
            let k = b["kind"] as? String == "mic" ? "Privacy_Microphone" : "Privacy_AudioCapture"
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?" + k)!); return nil
        default: throw KashaError(code: "bad-call")
        }
    }
}
