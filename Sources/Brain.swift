import Foundation
import FoundationModels

/// Optional summaries by the model built into macOS. Free and offline, but only when Apple Intelligence is on.
@MainActor enum Brain {
    static var state: String {
        switch SystemLanguageModel.default.availability {
        case .available: return "ready"
        case .unavailable(.appleIntelligenceNotEnabled): return "disabled"
        case .unavailable(.modelNotReady): return "loading"
        default: return "none"
        }
    }

    static func summary(_ m: Meeting, since: Double, ui: String) async throws -> String {
        guard state == "ready" else { throw KashaError(code: "ai-" + state) }
        let lines = m.segments.filter { $0.t + $0.d >= since }.map { ($0.who == "me" ? "Me: " : "Them: ") + $0.text }
        // The model reads about 4,000 tokens at once, so long meetings are summarised in parts first.
        var parts: [String] = [""]
        for l in lines { if parts[parts.count - 1].count + l.count > 6500 { parts.append("") }; parts[parts.count - 1] += l + "\n" }
        let rule = "Use only facts from the transcript. Write short plain bullet points starting with '- '. Name agreements, tasks with owner and deadline, and open questions. If there are none, say so."
        var out: [String] = []
        for p in parts where !p.isEmpty { out.append(try await LanguageModelSession(instructions: rule).respond(to: "Transcript:\n" + p).content) }
        var text = out.joined(separator: "\n")
        if out.count > 1 { text = try await LanguageModelSession(instructions: rule).respond(to: "Merge these notes of one meeting, remove repeats:\n" + String(text.prefix(9000))).content }
        if ui == "ru", let t = await Translator("en-US", "ru") {
            var ru: [String] = []
            for l in text.components(separatedBy: "\n") { t.translate(l) { ru.append($0 ?? l) } }
            await t.drain()
            return ru.joined(separator: "\n")
        }
        return text
    }
}
