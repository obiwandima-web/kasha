import Foundation

struct Segment: Codable { var id: Int; var who: String; var t: Double; var d: Double; var text: String; var tr: String?; var lang: String? = nil }   // lang only where it differs from the meeting's
struct Note: Codable { var id: String; var t: Double?; var text: String; var star: Bool? }
struct Question: Codable { var text: String; var done: Bool }

struct Meeting: Codable {
    var id: String
    var title: String
    var goal: String = ""
    var lang: String
    var target: String
    var started: Double
    var duration: Double = 0
    var status: String = "live"          // live | done | interrupted
    var questions: [Question] = []
    var notes: [Note] = []
    var segments: [Segment] = []
    var audio: [String] = []             // file names inside the meeting folder
    var importedFrom: String? = nil      // absolute path when the meeting was made from an audio file

    /// Languages in the order they were spoken.
    var langs: [String] { segments.reduce(into: [lang]) { l, s in if let x = s.lang, !l.contains(x) { l.append(x) } } }
}

func clock(_ t: Double) -> String {
    let s = max(0, Int(t)), h = s / 3600
    return h > 0 ? String(format: "%d:%02d:%02d", h, s % 3600 / 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
}

/// Every meeting is a plain folder in ~/Kasha, readable without the app.
enum Store {
    static var root: URL = {
        if let p = ProcessInfo.processInfo.environment["KASHA_HOME"] { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Kasha")
    }()

    static func dir(_ id: String) -> URL { root.appendingPathComponent(id) }

    /// Ids come from the page, so never let one point outside the root folder.
    static func valid(_ id: String) -> Bool {
        !id.isEmpty && !id.contains("/") && !id.hasPrefix(".") && FileManager.default.fileExists(atPath: dir(id).appendingPathComponent("meeting.json").path)
    }

    static func newId(_ title: String, _ date: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HHmm"
        let slug = title.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-").prefix(40)
        let base = f.string(from: date) + (slug.isEmpty ? "" : "_" + slug)
        var id = base, n = 2
        while FileManager.default.fileExists(atPath: dir(id).path) { id = "\(base)_\(n)"; n += 1 }
        return id
    }

    static func save(_ m: Meeting) throws {
        let d = dir(m.id)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(m).write(to: d.appendingPathComponent("meeting.json"), options: .atomic)
        try markdown(m, translation: true).write(to: d.appendingPathComponent("meeting.md"), atomically: true, encoding: .utf8)
    }

    static func load(_ id: String) -> Meeting? {
        guard let data = try? Data(contentsOf: dir(id).appendingPathComponent("meeting.json")) else { return nil }
        return try? JSONDecoder().decode(Meeting.self, from: data)
    }

    static func all() -> [Meeting] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.compactMap { valid($0) ? load($0) : nil }.sorted { $0.started > $1.started }
    }

    /// Meetings that were being recorded when the app or the Mac died keep their text; only the label changes.
    static func recover() {
        for var m in all() where m.status == "live" {
            m.status = "interrupted"
            if let last = m.segments.last { m.duration = max(m.duration, last.t + last.d) }
            try? save(m)
            Task { @MainActor [m] in var m = m; m.audio = await AudioFiles.settle(m); if var now = load(m.id) { now.audio = m.audio; try? save(now) } }
        }
    }

    static func markdown(_ m: Meeting, translation: Bool, since: Double = 0) -> String {
        let ru = Settings.shared.ui == "ru"
        func l(_ r: String, _ e: String) -> String { ru ? r : e }
        let f = DateFormatter(); f.locale = Locale(identifier: ru ? "ru_RU" : "en_GB"); f.dateStyle = .long; f.timeStyle = .short
        var o = "# \(m.title.isEmpty ? l("Встреча", "Meeting") : m.title)\n\n\(f.string(from: Date(timeIntervalSince1970: m.started))) · \(clock(m.duration)) · \(m.langs.joined(separator: ", "))\n"
        if !m.goal.isEmpty { o += "\n**\(l("Цель", "Goal")):** \(m.goal)\n" }
        if !m.questions.isEmpty {
            o += "\n## \(l("Вопросы к встрече", "Questions to cover"))\n\n" + m.questions.map { "- [\($0.done ? "x" : " ")] \($0.text)" }.joined(separator: "\n") + "\n"
        }
        let notes = m.notes.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !notes.isEmpty {
            o += "\n## \(l("Мои заметки", "My notes"))\n\n" + notes.map { "- " + ($0.t.map { "[\(clock($0))] " } ?? "") + ($0.star == true ? "★ " : "") + $0.text }.joined(separator: "\n") + "\n"
        }
        o += "\n## \(l("Расшифровка", "Transcript"))\n"
        let single = m.importedFrom != nil
        var who = ""
        for s in m.segments where s.t + s.d >= since {
            if s.who != who || single {
                who = s.who
                o += "\n**[\(clock(s.t))]\(single ? "" : " " + (who == "me" ? l("Я", "Me") : l("Собеседники", "Them")))** "
            }
            o += s.text + " "
            if translation, let t = s.tr, !t.isEmpty { o += "\n> \(t)\n\n" } 
        }
        return o + "\n"
    }
}

final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard
    var ui: String { d.string(forKey: "ui") ?? (Locale.preferredLanguages.first?.hasPrefix("ru") == true ? "ru" : "en") }
    var lang: String { d.string(forKey: "lang") ?? "en-US" }
    var target: String { d.string(forKey: "target") ?? (ui == "ru" ? "ru" : "") }
    var mic: Bool { d.object(forKey: "mic") as? Bool ?? true }
    var system: Bool { d.object(forKey: "system") as? Bool ?? true }
    var keepAudio: Bool { d.object(forKey: "keepAudio") as? Bool ?? true }
    var showTr: Bool { d.object(forKey: "showTr") as? Bool ?? true }
    var pin: Bool { d.bool(forKey: "pin") }
    var fs: Int { d.object(forKey: "fs") as? Int ?? 16 }
    var read: Bool { d.bool(forKey: "read") }
    var hideOr: Bool { d.bool(forKey: "hideOr") }
    var from: String { d.string(forKey: "from") ?? "" }
    var recent: String { d.string(forKey: "recent") ?? "" }   // meeting languages, the latest first
    var tourSeen: Bool { d.bool(forKey: "tourSeen") }
    var consentSeen: Bool { d.bool(forKey: "consentSeen") }
    var json: [String: Any] {
        ["ui": ui, "lang": lang, "target": target, "mic": mic, "system": system, "keepAudio": keepAudio, "showTr": showTr, "pin": pin, "fs": fs, "read": read, "hideOr": hideOr, "consentSeen": consentSeen, "from": from, "recent": recent, "tourSeen": tourSeen]
    }
    func set(_ v: [String: Any]) { for (k, x) in v where json[k] != nil { d.set(x, forKey: k) } }
}
