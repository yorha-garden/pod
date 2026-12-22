import AppKit
import Testing
@testable import PodKit

@Suite("Volume and brightness keys")
struct LevelKeyTests {
    private func key(_ code: Int, down: Bool = true, _ modifiers: NSEvent.ModifierFlags = []) -> LevelKey? {
        LevelKey(data: code << 16 | (down ? 0xA : 0xB) << 8, modifiers: modifiers)
    }

    @Test("The level keys are told apart, pressed and released")
    func mapping() {
        #expect(key(0)?.action == .volumeUp)
        #expect(key(1)?.action == .volumeDown)
        #expect(key(2)?.action == .brightnessUp)
        #expect(key(3)?.action == .brightnessDown)
        #expect(key(7)?.action == .mute)
        #expect(key(0)?.isDown == true)
        #expect(key(0, down: false)?.isDown == false)
    }

    @Test("Other special keys, and Option on its own, are left to macOS")
    func leavesTheRest() {
        // Play, next and previous.
        for code in [16, 17, 18] {
            #expect(key(code) == nil)
        }
        #expect(key(0, .option) == nil)
    }

    @Test("A press moves one step, a fine one a quarter of it, and never past the ends")
    func steps() throws {
        let up = try #require(key(0)), down = try #require(key(1))
        let fine = try #require(key(0, [.shift, .option]))

        #expect(up.moved(from: 0.5) == 0.5625)
        #expect(down.moved(from: 0.5) == 0.4375)
        #expect(fine.moved(from: 0.5) == 0.515625)
        #expect(up.moved(from: 1) == 1)
        #expect(down.moved(from: 0) == 0)
    }

    @Test("A level between two steps lands on the next one, not between two again")
    func snaps() throws {
        #expect(try #require(key(0)).moved(from: 0.52) == 0.5625)
        #expect(try #require(key(1)).moved(from: 0.52) == 0.5)
    }
}
