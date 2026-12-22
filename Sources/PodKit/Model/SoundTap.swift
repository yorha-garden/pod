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
    /// Whether listening has come to nothing before, most likely because the
    /// user has refused it. The bars then no longer wait for it.
    private var hasHeardNothing = false
    /// How long an open tap may stay silent before the bars move on their own.
    private static let patience: TimeInterval = 3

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
        if levels.isHeard {
            hasHeardNothing = false
        }
        session?.stop()
        session = nil
        levels.set(hasHeardNothing ? .unheard : .waiting)
        if let player {
            open(player, turn: turn, retriesLeft: Self.retries)
        }
    }

    private func open(_ player: MusicPlayer, turn: Int, retriesLeft: Int) {
        guard #available(macOS 14.2, *) else {
            giveUp(on: turn)
            return
        }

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
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in
                        self?.giveUp(on: turn)
                    }
                } else if retriesLeft > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                        guard let self, self.turn == turn else { return }
                        self.open(player, turn: turn, retriesLeft: retriesLeft - 1)
                    }
                } else {
                    self.giveUp(on: turn)
                }
            }
        }
    }

    private func giveUp(on turn: Int) {
        guard self.turn == turn, !levels.isHeard else { return }
        hasHeardNothing = true
        levels.giveUpWaiting()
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
                levels.set(.heard(analyzer.strengths))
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
