import AVFoundation
import Network

/// The sound of one Chrome tab. macOS only gives out a browser's sound as a whole, so the small extension in chrome/ sends a single tab here,
/// over a socket that exists on this Mac only and answers nobody but that extension.
final class TabAudio: @unchecked Sendable {
    static let shared = TabAudio(), id = "tab", origin = "chrome-extension://agpobmbhehiiljhjobpmhcfkpdcmmmbn"
    private let port = NWEndpoint.Port(rawValue: ProcessInfo.processInfo.environment["KASHA_PORT"].flatMap { UInt16($0) } ?? 47831)!
    private let queue = DispatchQueue(label: "kasha.tab", qos: .userInitiated), lock = NSLock()
    private var listener: NWListener?, link: NWConnection?, format: AVAudioFormat?
    private var sink: ((AVAudioPCMBuffer) -> Void)?, name: String?

    /// The page title of the connected tab, nil while there is none.
    var title: String? { lock.withLock { name } }
    /// Called on the main thread when a tab connects (its title) or goes away (nil).
    var onChange: ((String?) -> Void)?
    var onBuffer: ((AVAudioPCMBuffer) -> Void)? { get { lock.withLock { sink } } set { lock.withLock { sink = newValue } } }

    func start() { queue.async { self.listen() } }

    private func listen() {
        let ws = NWProtocolWebSocket.Options(), p = NWParameters.tcp
        ws.autoReplyPing = true; ws.maximumMessageSize = 1 << 17
        ws.setClientRequestHandler(queue) { _, headers in
            let ours = headers.contains { $0.name.lowercased() == "origin" && $0.value == TabAudio.origin }   // a web page must not be able to talk to Kasha
            return .init(status: ours ? .accept : .reject, subprotocol: nil)
        }
        p.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port); p.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: p) else { return again() }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] s in if case .failed = s { l.cancel(); self?.again() } }
        l.start(queue: queue); listener = l
    }
    private func again() { queue.asyncAfter(deadline: .now() + 10) { [weak self] in self?.listen() } }

    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self, weak c] s in
            guard let self, let c else { return }
            switch s { case .failed, .cancelled: self.gone(c); default: break }
        }
        c.start(queue: queue); read(c)
    }

    private func read(_ c: NWConnection) {
        c.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            let m = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            guard error == nil, let m, m.opcode != .close else { c.cancel(); return self.gone(c) }
            if let data, m.opcode == .text { self.hello(c, data) } else if let data, m.opcode == .binary, c === self.link { self.sound(data) }
            self.read(c)
        }
    }

    private func hello(_ c: NWConnection, _ d: Data) {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let rate = j["rate"] as? Double, (8000...192_000).contains(rate),
              let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false) else { return c.cancel() }
        let old = link; link = c; format = f; if old !== c { old?.cancel() }
        change(String((j["title"] as? String ?? "").prefix(200)))
    }

    private func sound(_ d: Data) {
        let n = d.count / 2
        guard let use = onBuffer, let f = format, n > 0, let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)), let out = b.floatChannelData?[0] else { return }
        b.frameLength = AVAudioFrameCount(n)
        d.withUnsafeBytes { p in for i in 0..<n { out[i] = Float(Int16(littleEndian: p.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768 } }
        use(b)
    }

    private func gone(_ c: NWConnection) { guard c === link else { return }; link = nil; change(nil) }
    private func change(_ t: String?) { lock.withLock { name = t }; DispatchQueue.main.async { self.onChange?(t) } }

    // MARK: the extension's files

    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Kasha/Kasha for Chrome")
    /// Chrome loads the extension from a folder that has to stay put, so it lives outside the app. A newer Kasha renews it.
    static func unpack(force: Bool) throws {
        let fm = FileManager.default, src = Bundle.main.resourceURL!.appendingPathComponent("chrome")
        guard force || fm.fileExists(atPath: folder.path) else { return }
        for case let u as URL in fm.enumerator(at: src, includingPropertiesForKeys: [.isRegularFileKey])! where (try u.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true {
            let to = folder.appendingPathComponent(String(u.standardizedFileURL.path.dropFirst(src.standardizedFileURL.path.count + 1))), d = try Data(contentsOf: u)
            guard (try? Data(contentsOf: to)) != d else { continue }
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try d.write(to: to, options: .atomic)
        }
    }
}
