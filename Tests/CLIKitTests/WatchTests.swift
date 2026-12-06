import ArgumentParser
import Foundation
import Testing
@testable import CLIKit

@Suite("Watch")
struct WatchTests {

    @Test("Durations read seconds, minutes, hours and days")
    func durations() {
        #expect(WatchDuration.seconds("90") == 90)
        #expect(WatchDuration.seconds("30s") == 30)
        #expect(WatchDuration.seconds("5m") == 300)
        #expect(WatchDuration.seconds("2h") == 7_200)
        #expect(WatchDuration.seconds("1d") == 86_400)
        #expect(WatchDuration.seconds("0") == nil)
        #expect(WatchDuration.seconds("soon") == nil)
    }

    @Test("A first look is the baseline; later looks report only the new, in order")
    func unseen() {
        var memory = WatchMemory()
        let r1 = memory.unseen(["a", "b"])

        #expect(r1.isEmpty)
        memory.isFirstLook = false
        let r2 = memory.unseen(["c", "a", "d"])

        #expect(r2 == ["c", "d"])
        let r3 = memory.unseen(["a", "c", "d"])
        #expect(r3.isEmpty)
    }

    @Test("A first look can report everything when asked")
    func firstLookReported() {
        var memory = WatchMemory()
        let r4 = memory.unseen(["a", "b"], reportFirstLook: true)

        #expect(r4 == ["a", "b"])
    }

    @Test("A value's first reading is the baseline; a change returns the old value")
    func changes() {
        var memory = WatchMemory()
        let r5 = memory.changed("price", to: "£10")

        #expect(r5 == nil)
        let r6 = memory.changed("price", to: "£10")
        #expect(r6 == nil)
        let r7 = memory.changed("price", to: "£8")
        #expect(r7 == .some("£10"))
    }

    @Test("A condition fires when it becomes true, once, and re-arms when it stops")
    func edges() {
        var memory = WatchMemory()
        let r8 = memory.becameTrue("in-stock", true)

        #expect(r8)
        let stillTrue = memory.becameTrue("in-stock", true)
        #expect(!stillTrue)
        let stopped = memory.becameTrue("in-stock", false)
        #expect(!stopped)
        let r9 = memory.becameTrue("in-stock", true)

        #expect(r9)
    }

    @Test("Memory survives a save and load, and a saved memory is not a first look")
    func persistence() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString)")
        setenv("XDG_STATE_HOME", dir.path, 1)
        defer { unsetenv("XDG_STATE_HOME"); try? FileManager.default.removeItem(at: dir) }
        let store = WatchStore(tool: "test", identity: "https://example.com .price")
        #expect(store.load().isFirstLook)
        var memory = store.load()
        _ = memory.unseen(["x"])
        _ = memory.changed("k", to: "v")
        _ = memory.becameTrue("c", true)
        try store.save(memory)
        let back = store.load()
        #expect(!back.isFirstLook)
        #expect(back.seen == ["x"] && back.values == ["k": "v"] && back.met == ["c"])
        // A different watch has its own memory; a named one is readable on disk.
        #expect(WatchStore(tool: "test", identity: "other").load().isFirstLook)
        #expect(WatchStore(tool: "test", identity: "x", name: "my price/watch").url.lastPathComponent == "my-price-watch.json")
        store.forget()
        #expect(store.load().isFirstLook)
    }

    @Test("Seen keys are trimmed to what is still upstream plus a bounded tail")
    func trimming() {
        var memory = WatchMemory()
        memory.seen = Set((0..<100).map(String.init))
        memory.trimSeen(keeping: ["1", "2"], limit: 10)
        #expect(memory.seen.count == 10)
        #expect(memory.seen.isSuperset(of: ["1", "2"]))
    }

    @Test("Shared options refuse contradictions and too-fast polling")
    func options() throws {
        #expect(throws: (any Error).self) { try WatchOptions.parse(["--once", "--keep"]).validate(minimumEvery: 60) }
        #expect(throws: (any Error).self) { try WatchOptions.parse(["--every", "10s"]).validate(minimumEvery: 60) }
        #expect(throws: (any Error).self) { try WatchOptions.parse(["--every", "soon"]).validate(minimumEvery: 60) }
        try WatchOptions.parse(["--every", "5m", "--keep"]).validate(minimumEvery: 60)
        #expect(try WatchOptions.parse(["--every", "5m"]).interval(default: 60) == 300)
        #expect(try WatchOptions.parse([]).interval(default: 60) == 60)
    }
}
