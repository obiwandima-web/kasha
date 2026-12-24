import AppKit
import CoreAudio

/// Apps people hold calls in. "" as an id means the whole Mac.
struct CallApp {
    let ids: [String], name: String, browser: Bool
    init(_ name: String, _ ids: String..., browser: Bool = false) { self.ids = ids; self.name = name; self.browser = browser }

    static let known = [
        CallApp("Zoom", "us.zoom.xos"), CallApp("Microsoft Teams", "com.microsoft.teams2", "com.microsoft.teams"),
        CallApp("FaceTime", "com.apple.FaceTime"), CallApp("Slack", "com.tinyspeck.slackmacgap"), CallApp("Discord", "com.hnc.Discord"),
        CallApp("Telegram", "ru.keepcoder.Telegram", "com.tdesktop.Telegram", "org.telegram.desktop"), CallApp("WhatsApp", "net.whatsapp.WhatsApp"),
        CallApp("Webex", "Cisco-Systems.Spark", "com.webex.meetingmanager", "com.cisco.webexmeetingsapp"),
        CallApp("Signal", "org.whispersystems.signal-desktop"), CallApp("Viber", "com.viber.osx"),
        CallApp("Google Chrome", "com.google.Chrome", browser: true), CallApp("Safari", "com.apple.Safari", browser: true),
        CallApp("Microsoft Edge", "com.microsoft.edgemac", browser: true), CallApp("Arc", "company.thebrowser.Browser", browser: true),
        CallApp("Dia", "company.thebrowser.dia", browser: true), CallApp("Firefox", "org.mozilla.firefox", browser: true),
        CallApp("Brave", "com.brave.Browser", browser: true), CallApp("Opera", "com.operasoftware.Opera", browser: true),
        CallApp("Vivaldi", "com.vivaldi.Vivaldi", browser: true), CallApp("Yandex Browser", "ru.yandex.desktop.yandex-browser", browser: true),
    ]
    static func ids(_ id: String) -> [String] { known.first { $0.ids.contains(id) }?.ids ?? [id] }

    /// The known apps that are on this Mac, plus any other open app that has touched the sound. Zoom and Teams are listed even when missing.
    static func list() -> [[String: Any]] {
        let open = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var out: [[String: Any]] = known.enumerated().compactMap { i, a in
            let installed = a.ids.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
            guard installed || i < 2 else { return nil }
            return ["id": a.ids[0], "name": a.name, "browser": a.browser, "installed": installed, "open": a.ids.contains(where: open.contains)]
        }
        var seen = Set(known.flatMap(\.ids) + [Bundle.main.bundleIdentifier ?? ""])
        for o in AudioProcess.all() {
            guard let a = AudioProcess.owner(o), a.activationPolicy == .regular, let id = a.bundleIdentifier, seen.insert(id).inserted, !id.hasPrefix("com.google.Chrome.app.") else { continue }
            out.append(["id": id, "name": a.localizedName ?? id, "browser": false, "installed": true, "open": true])
        }
        return out
    }
}

/// Core Audio's list of processes that use sound. Browsers and Zoom play through helper processes, so each one is traced back to its app.
enum AudioProcess {
    static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain) }

    static func all() -> [AudioObjectID] {
        var a = address(kAudioHardwarePropertyProcessObjectList), n = UInt32(0); let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var v = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &v) == noErr else { return [] }
        return Array(v.prefix(Int(n) / MemoryLayout<AudioObjectID>.size))
    }
    static func pid(_ o: AudioObjectID) -> pid_t {
        var a = address(kAudioProcessPropertyPID), p = pid_t(-1), n = UInt32(MemoryLayout<pid_t>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &p) == noErr ? p : -1
    }
    static func bundle(_ o: AudioObjectID) -> String {
        var a = address(kAudioProcessPropertyBundleID), s = "" as CFString, n = UInt32(MemoryLayout<CFString>.size)
        return withUnsafeMutablePointer(to: &s) { AudioObjectGetPropertyData(o, &a, 0, nil, &n, $0) } == noErr ? s as String : ""
    }

    /// macOS knows which app a helper works for (Safari's sound comes from a shared WebKit process). The call is not in the public headers, so its absence is fine.
    private static let responsible: (@convention(c) (pid_t) -> pid_t)? =
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }
    static func owner(_ o: AudioObjectID) -> NSRunningApplication? {
        let p = pid(o); guard p > 0 else { return nil }
        if let r = responsible?(p), r > 0, let a = NSRunningApplication(processIdentifier: r) { return a }
        return NSRunningApplication(processIdentifier: p)
    }

    static func of(_ app: String) -> [AudioObjectID] {
        let ids = CallApp.ids(app)
        return all().filter { o in
            if let b = owner(o)?.bundleIdentifier, ids.contains(b) { return true }
            let b = bundle(o)
            if ids.contains(where: { b == $0 || b.hasPrefix($0 + ".") }) { return true }
            return app == "com.apple.FaceTime" && b == "com.apple.avconferenced"   // FaceTime's voice belongs to a system service
        }.sorted()
    }
}
