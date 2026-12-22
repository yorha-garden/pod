import AudioToolbox
import CoreAudio
import Foundation

/// Reports changes to the volume of whatever the sound is playing through.
///
/// Only changes: neither the level at launch nor the one a newly connected
/// device brings along is something the user has just done. A device without a
/// volume of its own, such as most displays, reports nothing.
@MainActor
public final class VolumeMonitor {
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
    }

    private func refresh() {
        followDefaultDevice()

        guard let latest = reading(), latest != last else { return }
        last = latest
        onChange(latest)
    }

    private func reading() -> LevelReading? {
        guard let volume: Float32 = Self.read(device, Self.volume) else { return nil }
        let mute: UInt32? = Self.read(device, Self.mute)
        return LevelReading(.volume(isMuted: mute == 1), fraction: Double(volume))
    }

    // MARK: Core Audio

    private static let defaultOutput = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
    private static let volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
    private static let mute = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)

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
