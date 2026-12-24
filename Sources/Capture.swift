import AVFoundation
import CoreAudio
import AudioToolbox

struct KashaError: Error { let code: String }

private func check(_ s: OSStatus, _ code: String) throws { if s != noErr { throw KashaError(code: code) } }

private func address(_ sel: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}

/// What the Mac plays, or what one app plays, through a Core Audio process tap. No virtual driver.
final class SystemAudio {
    private let app: String, sys = AudioObjectID(kAudioObjectSystemObject)
    private var desc: CATapDescription?, tapped: [AudioObjectID] = [], processes: AudioObjectPropertyListenerBlock?
    /// app: a bundle id, or "" for the whole Mac.
    init(app: String = "") { self.app = app }

    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "kasha.system", qos: .userInitiated)
    private var listener: AudioObjectPropertyListenerBlock?

    func start() throws {
        try open()
        // Follow the default output: plugging in headphones mid-call must not silence the recording.
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if self.listener != nil { try? self.open() } }
        }
        listener = block
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(sys, &a, .main, block)
        guard !app.isEmpty else { return }
        // The app may be opened after the recording starts, and browsers add helper processes as they go.
        let follow: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.follow() }
        processes = follow
        a = address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(sys, &a, .main, follow)
    }

    private func follow() {
        guard processes != nil, device != kAudioObjectUnknown, let d = desc else { return }
        let now = AudioProcess.of(app)
        guard now != tapped else { return }
        d.processes = now
        var a = address(kAudioTapPropertyDescription), ref = d
        let s = withUnsafeMutablePointer(to: &ref) { AudioObjectSetPropertyData(tap, &a, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), $0) }
        if s == noErr { tapped = now } else { close(); try? open() }
    }

    func stop() {
        if let l = listener {
            var a = address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, l)
            listener = nil
        }
        if let l = processes { var a = address(kAudioHardwarePropertyProcessObjectList); AudioObjectRemovePropertyListenerBlock(sys, &a, .main, l); processes = nil }
        close()
    }

    private func open() throws {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice), out = AudioObjectID(0), size = UInt32(4)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &out), "no-output")
        a = address(kAudioDevicePropertyDeviceUID); size = UInt32(MemoryLayout<CFString>.size)
        var uid = "" as CFString
        try check(withUnsafeMutablePointer(to: &uid) { AudioObjectGetPropertyData(out, &a, 0, nil, &size, $0) }, "no-output")

        tapped = app.isEmpty ? [] : AudioProcess.of(app)
        let d = app.isEmpty ? CATapDescription(stereoGlobalTapButExcludeProcesses: []) : CATapDescription(stereoMixdownOfProcesses: tapped)
        desc = d
        d.name = "Kasha"; d.isPrivate = true; d.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(d, &tap), "system-audio")

        a = address(kAudioTapPropertyFormat); size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var asbd = AudioStreamBasicDescription()
        try check(AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &asbd), "system-audio")
        guard let format = AVAudioFormat(streamDescription: &asbd) else { throw KashaError(code: "system-audio") }

        let desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Kasha", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: uid, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]],
        ]
        try check(AudioHardwareCreateAggregateDevice(desc as CFDictionary, &device), "system-audio")
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { [weak self] _, input, _, _, _ in
            // A headset adds its own microphone stream before the tap, so the tap is always the last one.
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let self, let last = list.last, let src = last.mData, asbd.mBytesPerFrame > 0 else { return }
            let frames = last.mDataByteSize / asbd.mBytesPerFrame
            guard frames > 0, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            b.frameLength = frames
            let dst = UnsafeMutableAudioBufferListPointer(b.mutableAudioBufferList)
            let n = min(dst.count, list.count)
            if format.isInterleaved { memcpy(dst[0].mData!, src, Int(min(last.mDataByteSize, dst[0].mDataByteSize))) }
            else { for i in 0..<n { let s = list[list.count - n + i]; memcpy(dst[i].mData!, s.mData!, Int(min(s.mDataByteSize, dst[i].mDataByteSize))) } }
            self.onBuffer?(b)
        }, "system-audio")
        try check(AudioDeviceStart(device, proc), "system-audio")
    }

    private func close() {
        if device != kAudioObjectUnknown {
            if let p = proc { AudioDeviceStop(device, p); AudioDeviceDestroyIOProcID(device, p) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        proc = nil; device = AudioObjectID(kAudioObjectUnknown); tap = AudioObjectID(kAudioObjectUnknown)
    }
}

final class Microphone {
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    private var engine = AVAudioEngine()
    private var observer: NSObjectProtocol?

    func start() throws {
        try open()
    }

    private func open() throws {
        engine = AVAudioEngine()
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw KashaError(code: "no-mic") }
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] b, _ in self?.onBuffer?(b) }
        engine.prepare()
        do { try engine.start() } catch { throw KashaError(code: "no-mic") }
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { try? self.open() }
        }
    }

    func stop() {
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

/// Plays a file into a channel at real speed. Used by --selftest instead of live devices.
final class FileFeed {
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    private var timer: DispatchSourceTimer?
    init(_ path: String) throws { file = try AVAudioFile(forReading: URL(fileURLWithPath: path)) }
    private let file: AVAudioFile
    func start() {
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "kasha.feed"))
        t.schedule(deadline: .now(), repeating: 0.1)
        t.setEventHandler { [self] in
            let n = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
            guard let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: n), (try? file.read(into: b, frameCount: n)) != nil, b.frameLength > 0 else { return }
            onBuffer?(b)
        }
        t.resume(); timer = t
    }
    func stop() { timer?.cancel(); timer = nil }
}
