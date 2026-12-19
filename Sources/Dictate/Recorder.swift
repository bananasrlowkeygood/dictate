import AVFoundation
import CoreAudio

/// Captures the mic as 16 kHz mono floats. AVAudioEngine work stays on its own
/// queue: blocking the main thread here breaks double-tap timing.
final class Recorder {
    var onLevel: ((Float) -> Void)?

    /// A fresh engine per recording, released when it stops. An engine left alive keeps an input
    /// that follows the default mic, so it grabbed the Sonos Ace when it connected and dropped it into call mode.
    private var engine: AVAudioEngine?
    private let queue = DispatchQueue(label: "dictate.audio")
    private let lock = NSLock()
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private var samples: [Float] = []

    func start() {
        queue.async { [self] in
            lock.lock(); samples.removeAll(keepingCapacity: true); lock.unlock()
            // Never fall back to the default input: with no desk mic that is the Sonos Ace.
            guard var device = Microphone.pick() else {
                log("No mic to record from")
                return
            }
            let engine = AVAudioEngine()
            let input = engine.inputNode
            guard let unit = input.audioUnit,
                  AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                       &device, UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr else {
                log("Couldn't open mic: \(Microphone.label(device))")
                return
            }
            log("Mic: \(Microphone.label(device))")
            converter = nil
            // nil taps whatever format the mic has right now. A format read a moment earlier
            // can already be stale, and a mismatch kills the app.
            input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
                self?.append(buffer)
            }
            do {
                engine.prepare()
                try engine.start()
                self.engine = engine
            } catch {
                log("Audio engine failed: \(error.localizedDescription)")
            }
        }
    }

    func stop(completion: @escaping ([Float]) -> Void) {
        queue.async { [self] in
            if let engine {
                engine.inputNode.removeTap(onBus: 0)
                engine.stop()
                self.engine = nil
            }
            lock.lock(); let out = samples; lock.unlock()
            completion(out)
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
        }
        guard let converter else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let data = out.floatChannelData, out.frameLength > 0 else { return }
        let chunk = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
        let rms = sqrt(chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count))
        lock.lock(); samples.append(contentsOf: chunk); lock.unlock()
        onLevel?(rms)
    }
}

/// Chooses the mic to record from, or nil when there's no usable one. Bluetooth headset mics
/// (Sonos Ace, AirPods) are never used: recording from one switches the headset into call mode,
/// which drops its playback to muffled 16 kHz mono. The iPhone's Continuity mic is not a desk mic,
/// and CoreAudio's default-device aggregates can wrap the headset mic, so those are skipped too.
enum Microphone {
    static func pick() -> AudioDeviceID? {
        let inputs = devices.filter { channels($0) > 0 && !avoid($0) }
        let current = defaultInput
        if inputs.contains(current) { return current }
        return inputs.first { uid($0).contains(":Studio Display:") } ?? inputs.first
    }

    private static func avoid(_ id: AudioDeviceID) -> Bool {
        transport(id) == kAudioDeviceTransportTypeBluetooth
            || transport(id) == kAudioDeviceTransportTypeBluetoothLE
            || transport(id) == kAudioDeviceTransportTypeContinuityCaptureWired
            || transport(id) == kAudioDeviceTransportTypeContinuityCaptureWireless
            || name(id).contains("iPhone")
            || name(id).contains("Teams")
            || uid(id).hasPrefix("CADefaultDeviceAggregate")
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var devices: [AudioDeviceID] {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size)
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids)
        return ids.sorted { uid($0) < uid($1) }
    }

    private static var defaultInput: AudioDeviceID {
        var a = address(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &a, 0, nil, &size, &id)
        return id
    }

    private static func transport(_ id: AudioDeviceID) -> UInt32 {
        var a = address(kAudioDevicePropertyTransportType)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value)
        return value
    }

    private static func channels(_ id: AudioDeviceID) -> Int {
        var a = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size)
        return Int(size)
    }

    static func label(_ id: AudioDeviceID) -> String { name(id) }

    private static func name(_ id: AudioDeviceID) -> String { string(id, kAudioObjectPropertyName) }
    private static func uid(_ id: AudioDeviceID) -> String { string(id, kAudioDevicePropertyDeviceUID) }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String {
        var a = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr, let value else { return "" }
        return value.takeRetainedValue() as String
    }
}
