import AudioToolbox
import CoreAudio
import Foundation

/// Reports changes to the volume of whatever the sound is playing through.
///
/// Only changes: neither the level at launch nor the one a newly connected
/// device brings along is something the user has just done. A device without a
/// volume of its own, such as most displays, reports nothing.
@MainActor
public final class VolumeMonitor: ObservableObject {
    /// The current output's volume, 0 to 1, or nil where it has none.
    @Published public private(set) var volume: Double?
    /// A symbol for the current output: this Mac, headphones, a speaker.
    @Published public private(set) var outputSymbol = "macbook"

    private let onChange: (LevelReading) -> Void
    private var device = AudioDeviceID(kAudioObjectUnknown)
    private var last: LevelReading?

    public init(onChange: @escaping (LevelReading) -> Void) {
        self.onChange = onChange
    }

    public func start() {
        listen(to: AudioObjectID(kAudioObjectSystemObject), Self.defaultOutput)
        followDefaultDevice()
    }

    private func followDefaultDevice() {
        let latest: AudioDeviceID = Self.read(
            AudioObjectID(kAudioObjectSystemObject), Self.defaultOutput
        ) ?? AudioDeviceID(kAudioObjectUnknown)
        guard latest != device else { return }

        for address in [Self.volume, Self.mute] {
            stopListening(to: device, address)
            listen(to: latest, address)
        }
        device = latest
        last = reading()
        volume = current
        outputSymbol = Self.symbol(for: Self.read(latest, Self.transport))
    }

    /// Sets the volume, and takes the mute off: a level nobody can hear is not
    /// what was asked for.
    public func set(_ volume: Double) {
        let level = min(max(volume, 0), 1)
        self.volume = level
        Self.write(UInt32(0), to: device, Self.mute)
        Self.write(Float32(level), to: device, Self.volume)
        // What the user drags on the island is already on the island.
        last = LevelReading(.volume(isMuted: false), fraction: level)
    }

    /// Applies a key. Turning the sound up or down takes the mute off.
    ///
    /// - Returns: where that leaves the sound, or nil where the output has no
    ///   volume to change.
    public func apply(_ key: LevelKey) -> LevelReading? {
        guard let current else { return nil }

        if key.action == .mute {
            guard let mute: UInt32 = Self.read(device, Self.mute) else { return nil }
            Self.write(UInt32(mute == 1 ? 0 : 1), to: device, Self.mute)
            last = LevelReading(.volume(isMuted: mute == 0), fraction: current)
        } else {
            set(key.moved(from: current))
        }
        return last
    }

    static func symbol(for transport: UInt32?) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "headphones"
        case kAudioDeviceTransportTypeAirPlay: "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "display"
        case kAudioDeviceTransportTypeUSB: "hifispeaker.fill"
        default: "macbook"
        }
    }

    private func refresh() {
        followDefaultDevice()
        volume = current

        guard let latest = reading(), latest != last else { return }
        last = latest
        onChange(latest)
    }

    private var current: Double? {
        let volume: Float32? = Self.read(device, Self.volume)
        return volume.map(Double.init)
    }

    private func reading() -> LevelReading? {
        guard let current else { return nil }
        let mute: UInt32? = Self.read(device, Self.mute)
        return LevelReading(.volume(isMuted: mute == 1), fraction: current)
    }

    // MARK: Core Audio

    private static let defaultOutput = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
    private static let volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
    private static let mute = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)

    private static let transport = address(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)

    private static func address(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: ExpressibleByIntegerLiteral & BitwiseCopyable>(
        _ object: AudioObjectID,
        _ address: AudioObjectPropertyAddress
    ) -> Value? {
        var address = address
        var value: Value = 0
        var size = UInt32(MemoryLayout<Value>.size)
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func write<Value: BitwiseCopyable>(
        _ value: Value,
        to object: AudioObjectID,
        _ address: AudioObjectPropertyAddress
    ) {
        var address = address
        var value = value
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }

    /// Core Audio calls back on a thread of its own.
    private static let listener: AudioObjectPropertyListenerProc = { _, _, _, context in
        guard let context else { return noErr }
        let monitor = Unmanaged<VolumeMonitor>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { monitor.refresh() }
        return noErr
    }

    /// Unretained: the monitor lives as long as the app.
    private var context: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    private func listen(to object: AudioObjectID, _ address: AudioObjectPropertyAddress) {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return }
        AudioObjectAddPropertyListener(object, &address, Self.listener, context)
    }

    private func stopListening(to object: AudioObjectID, _ address: AudioObjectPropertyAddress) {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return }
        AudioObjectRemovePropertyListener(object, &address, Self.listener, context)
    }
}
