import CoreGraphics
import Foundation

/// Tells a brightness the user has changed from one the light sensor has.
///
/// Both arrive the same way. A key press moves the brightness a sixteenth of
/// its range at once and a slider moves it quickly; the sensor drifts it there
/// in small steps over seconds. So a change counts when enough of it happens
/// within a moment, and goes on counting while more of it follows.
public struct BrightnessChangeFilter: Equatable, Sendable {
    /// How long a moment is.
    static let window: TimeInterval = 0.3
    /// How much of the range must change within one: half a key press.
    static let threshold = 0.03
    /// How soon more has to follow to be part of the same change.
    static let continuation: TimeInterval = 0.5

    private var recent: [Sample]
    private var lastDeliberate: TimeInterval?

    private struct Sample: Equatable {
        var value: Double
        var time: TimeInterval
    }

    /// - Parameter value: the brightness to begin from.
    public init(value: Double, at time: TimeInterval) {
        recent = [Sample(value: value, time: time)]
    }

    /// Feeds one reading; true when it is the user's doing.
    public mutating func isDeliberate(_ value: Double, at time: TimeInterval) -> Bool {
        // The last reading before the window is what the change starts from,
        // however long ago that was.
        while recent.count > 1, recent[1].time <= time - Self.window {
            recent.removeFirst()
        }
        let moved = abs(value - recent[0].value)
        recent.append(Sample(value: value, time: time))

        let continues = lastDeliberate.map { time - $0 < Self.continuation } ?? false
        guard moved >= Self.threshold || (continues && moved > 0) else { return false }

        lastDeliberate = time
        return true
    }
}

/// Reports changes the user makes to the built-in display's brightness.
///
/// There is no public way to read it. DisplayServices is what the system's own
/// controls use. Without it, or without a
/// built-in display, nothing is reported.
@MainActor
public final class BrightnessMonitor {
    private let onChange: (LevelReading) -> Void
    private let services = DisplayServices()
    private var display: CGDirectDisplayID?
    private var filter = BrightnessChangeFilter(value: 0, at: 0)

    public init(onChange: @escaping (LevelReading) -> Void) {
        self.onChange = onChange
    }

    /// Starts, or picks up the display again after displays have come or gone.
    public func followBuiltInDisplay() {
        guard let services else { return }

        let latest = Self.builtInDisplay().flatMap { services.canChange($0) ? $0 : nil }
        guard latest != display else { return }

        if let display {
            _ = services.unregister(display, context)
        }
        display = latest

        if let latest, let value = services.brightness(of: latest) {
            filter = BrightnessChangeFilter(value: value, at: ProcessInfo.processInfo.systemUptime)
            _ = services.register(latest, context, Self.listener)
        }
    }

    /// Applies a key.
    ///
    /// - Returns: where that leaves the display, or nil without one to change.
    public func apply(_ key: LevelKey) -> LevelReading? {
        guard let display, let services, let value = services.brightness(of: display) else { return nil }

        let latest = key.moved(from: value)
        guard services.set(display, Float(latest)) == 0 else { return nil }
        return LevelReading(.brightness, fraction: latest)
    }

    private func refresh() {
        guard let display, let value = services?.brightness(of: display) else { return }

        if filter.isDeliberate(value, at: ProcessInfo.processInfo.systemUptime) {
            onChange(LevelReading(.brightness, fraction: value))
        }
    }

    /// Called on a thread of the system's own.
    private static let listener: CFNotificationCallback = { _, context, _, _, _ in
        guard let context else { return }
        let monitor = Unmanaged<BrightnessMonitor>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { monitor.refresh() }
    }

    /// Unretained: the monitor lives as long as the app.
    private var context: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    private static func builtInDisplay() -> CGDirectDisplayID? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
}

/// The few calls Pod makes into the private DisplayServices framework, looked
/// up at run time so that Pod still launches if they ever go.
private struct DisplayServices {
    typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    typealias Register = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer, CFNotificationCallback) -> Int32
    typealias Unregister = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer) -> Int32

    let canChange: CanChange
    let set: Set
    let register: Register
    let unregister: Unregister
    private let get: Get

    init?() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard
            let library = dlopen(path, RTLD_LAZY),
            let canChange = dlsym(library, "DisplayServicesCanChangeBrightness"),
            let get = dlsym(library, "DisplayServicesGetBrightness"),
            let set = dlsym(library, "DisplayServicesSetBrightness"),
            let register = dlsym(library, "DisplayServicesRegisterForBrightnessChangeNotifications"),
            let unregister = dlsym(library, "DisplayServicesUnregisterForBrightnessChangeNotifications")
        else {
            return nil
        }
        self.canChange = unsafeBitCast(canChange, to: CanChange.self)
        self.get = unsafeBitCast(get, to: Get.self)
        self.set = unsafeBitCast(set, to: Set.self)
        self.register = unsafeBitCast(register, to: Register.self)
        self.unregister = unsafeBitCast(unregister, to: Unregister.self)
    }

    func brightness(of display: CGDirectDisplayID) -> Double? {
        var value: Float = 0
        return get(display, &value) == 0 ? Double(value) : nil
    }
}
