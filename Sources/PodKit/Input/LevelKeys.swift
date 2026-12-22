import AppKit

/// A press of one of the keyboard's volume or brightness keys.
public struct LevelKey: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case volumeUp, volumeDown, mute
        case brightnessUp, brightnessDown
    }

    public var action: Action
    public var isDown: Bool
    /// Shift and Option together move a quarter of a step, as they do in macOS.
    public var isFine: Bool

    /// How much of the range the press covers, up or down.
    public var step: Double {
        let size = isFine ? 1.0 / 64 : 1.0 / 16
        return switch action {
        case .volumeUp, .brightnessUp: size
        case .volumeDown, .brightnessDown: -size
        case .mute: 0
        }
    }

    /// Reads the system event the special keys send, or nil for one that is not
    /// about a level.
    ///
    /// - Parameter data: the event's `data1`: the key in the upper half, whether
    ///   it went down in the second byte.
    public init?(data: Int, modifiers: NSEvent.ModifierFlags) {
        switch (data >> 16) & 0xFFFF {
        case 0: action = .volumeUp
        case 1: action = .volumeDown
        case 2: action = .brightnessUp
        case 3: action = .brightnessDown
        case 7: action = .mute
        default: return nil
        }
        isDown = (data >> 8) & 0xFF == 0xA

        let held = modifiers.intersection([.shift, .option, .control, .command])
        isFine = held == [.shift, .option]
        // Option on its own opens the key's settings. That is the system's to do.
        if held == .option { return nil }
    }

    /// Where a press takes a level from. Levels sit on whole steps, so one that
    /// has drifted off them lands on the next rather than between two.
    public func moved(from level: Double) -> Double {
        guard step != 0 else { return level }
        let size = abs(step)
        let position = level / size
        let next = step > 0 ? (position + 0.01).rounded(.down) + 1 : (position - 0.01).rounded(.up) - 1
        return min(max(next * size, 0), 1)
    }
}

/// Takes the volume and brightness keys before macOS does, so the level shows
/// on the island and not in the system's own display as well.
///
/// Only the special keys reach the tap; ordinary typing is not among the events
/// it asks for. It needs the Accessibility permission. Without it nothing is
/// taken, macOS handles the keys as always, and Pod shows the change it sees.
@MainActor
public final class LevelKeyTap {
    /// Returns whether the press was handled. One that was not goes on to macOS.
    private let onKey: (LevelKey) -> Bool
    private var tap: CFMachPort?
    /// The keys whose press was taken, so that their release is too.
    private var taken: [LevelKey.Action] = []
    private var observer: NSObjectProtocol?

    /// The type of the events special keys send, which `CGEventType` leaves out.
    private static let systemDefined = CGEventType(rawValue: UInt32(NSEvent.EventType.systemDefined.rawValue))!
    private static let specialKeySubtype: Int16 = 8

    public init(onKey: @escaping (LevelKey) -> Bool) {
        self.onKey = onKey
    }

    /// Starts now if the permission is there, or as soon as it is given.
    ///
    /// - Parameter asks: whether macOS should ask the user for it.
    public func start(asks: Bool) {
        guard tap == nil else { return }

        let options = ["AXTrustedCheckOptionPrompt": asks] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) {
            install()
        }
        guard observer == nil else { return }

        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Posted just before the answer changes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if self?.tap == nil, AXIsProcessTrusted() {
                    self?.install()
                }
            }
        }
    }

    private func install() {
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: 1 << Self.systemDefined.rawValue,
            callback: Self.callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    /// On the main run loop. The tap is unretained: it lives as long as the app.
    private static let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let isTaken = MainActor.assumeIsolated {
            Unmanaged<LevelKeyTap>.fromOpaque(context).takeUnretainedValue().take(event, of: type)
        }
        return isTaken ? nil : Unmanaged.passUnretained(event)
    }

    private func take(_ event: CGEvent, of type: CGEventType) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return false
        }
        guard
            type == Self.systemDefined,
            let event = NSEvent(cgEvent: event), event.subtype.rawValue == Self.specialKeySubtype,
            let key = LevelKey(data: event.data1, modifiers: event.modifierFlags)
        else {
            return false
        }

        if key.isDown {
            let isHandled = onKey(key)
            if isHandled, !taken.contains(key.action) {
                taken.append(key.action)
            }
            return isHandled
        }
        guard let index = taken.firstIndex(of: key.action) else { return false }
        taken.remove(at: index)
        return true
    }
}
