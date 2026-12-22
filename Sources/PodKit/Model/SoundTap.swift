import AppKit
import AudioToolbox
import CoreAudio
import os

/// Listens to the one player the island follows, to move the bars with it.
///
/// A Core Audio process tap: it takes a copy of that app's sound and of no
/// other's, and leaves what comes out of the speakers alone. Nothing is kept —
/// each few hundredths of a second become six numbers and are gone. macOS asks
/// the user first, and hands over silence when refused, which is
/// indistinguishable from a silent track; so the bars go by the sound only once
/// some has been heard.
@MainActor
public final class SoundTap {
    private let levels: SoundLevels
    private var player: MusicPlayer?
    private var session: Session?
    /// Counts the changes of player, so a session that was being opened for an
    /// earlier one is recognised and closed.
    private var turn = 0

    /// Opening a tap waits for the user to answer macOS's question, so it never
    /// happens on the main thread.
    private let opening = DispatchQueue(label: "dev.yorha.pod.sound.opening", qos: .utility)

    /// How often to look for a player that has said it is playing but has not
    /// opened its audio yet.
    private static let retryDelay: TimeInterval = 1
    private static let retries = 5

    public init(levels: SoundLevels) {
        self.levels = levels
    }

    /// Listens to a player, or to nothing.
    public func follow(_ player: MusicPlayer?) {
        guard player != self.player else { return }

        self.player = player
        turn += 1
        close(session)
        session = nil
        if let player {
            open(player, turn: turn, retriesLeft: Self.retries)
        }
    }

    private func open(_ player: MusicPlayer, turn: Int, retriesLeft: Int) {
        guard #available(macOS 14.2, *) else { return }

        opening.async { [weak self, levels] in
            let processes = Self.processes(of: player)
            let session = processes.isEmpty ? nil : Session(processes: processes, levels: levels)

            DispatchQueue.main.async {
                guard let self, self.turn == turn else {
                    session?.stop()
                    return
                }
                if let session {
                    self.session = session
                } else if retriesLeft > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                        guard let self, self.turn == turn else { return }
                        self.open(player, turn: turn, retriesLeft: retriesLeft - 1)
                    }
                }
            }
        }
    }

    private func close(_ session: Session?) {
        session?.stop()
        levels.set(nil)
    }

    /// Core Audio's own objects for the player's processes. Spotify plays
    /// through a helper whose identifier starts with its own.
    private nonisolated static func processes(of player: MusicPlayer) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = Session.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }

        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &objects) == noErr else { return [] }

        return objects.filter { object in
            var address = Session.address(kAudioProcessPropertyBundleID)
            var identifier: Unmanaged<CFString>?
            var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &identifier) == noErr else { return false }
            let name = identifier?.takeRetainedValue() as String? ?? ""
            return name == player.bundleIdentifier || name.hasPrefix(player.bundleIdentifier + ".")
        }
    }

    /// One tap and the private device it is read through. A tap cannot be read
    /// by itself; an aggregate device with nothing else in it is how.
    private final class Session {
        private var tap = AudioObjectID(kAudioObjectUnknown)
        private var device = AudioObjectID(kAudioObjectUnknown)
        private var reader: AudioDeviceIOProcID?
        private let queue = DispatchQueue(label: "dev.yorha.pod.sound", qos: .userInteractive)

        @available(macOS 14.2, *)
        init?(processes: [AudioObjectID], levels: SoundLevels) {
            let description = CATapDescription(monoMixdownOfProcesses: processes)
            description.name = "Pod"
            description.isPrivate = true
            description.muteBehavior = .unmuted
            guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }

            let settings: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Pod",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
            ]
            var address = Self.address(kAudioTapPropertyFormat)
            var format = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)

            guard
                AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device) == noErr,
                AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr,
                format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
                var analyzer = SoundAnalyzer(sampleRate: format.mSampleRate)
            else {
                stop()
                return nil
            }

            // Only ever touched on the queue below.
            var hasHeard = false
            let status = AudioDeviceCreateIOProcIDWithBlock(&reader, device, queue) { _, input, _, _, _ in
                let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
                guard let buffer = buffers.first, let data = buffer.mData else { return }

                let samples = UnsafeBufferPointer(
                    start: data.assumingMemoryBound(to: Float.self),
                    count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                )
                if !hasHeard {
                    hasHeard = samples.contains { $0 != 0 }
                    guard hasHeard else { return }
                }
                analyzer.feed(samples)
                levels.set(analyzer.amplitudes)
            }
            guard status == noErr, AudioDeviceStart(device, reader) == noErr else {
                stop()
                return nil
            }
        }

        func stop() {
            if let reader {
                AudioDeviceStop(device, reader)
                AudioDeviceDestroyIOProcID(device, reader)
                // Let a block already under way finish, or it would set the
                // levels again after they were cleared.
                queue.sync {}
            }
            reader = nil
            if device != kAudioObjectUnknown {
                AudioHardwareDestroyAggregateDevice(device)
                device = AudioObjectID(kAudioObjectUnknown)
            }
            if tap != kAudioObjectUnknown, #available(macOS 14.2, *) {
                AudioHardwareDestroyProcessTap(tap)
                tap = AudioObjectID(kAudioObjectUnknown)
            }
        }

        static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
        }
    }
}
