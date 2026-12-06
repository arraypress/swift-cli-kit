//
//  WatchLoop.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//
//  The polling half of every `watch` command: one look, then wait, with the
//  shared rules — first look is the baseline, memory is saved after every
//  look, one failed look later on never ends a long watch, --once and
//  --for end it, and "nothing fired" is exit 1.
//

import Foundation

/// One thing a watch reports.
public struct WatchAlert: Sendable {

    /// Writes the alert's payload (through the command's emitter).
    public let emit: @Sendable () throws -> Void

    /// The banner text for `--notify`.
    public let summary: String

    public init(summary: String, emit: @escaping @Sendable () throws -> Void) {
        self.summary = summary
        self.emit = emit
    }

    /// An alert that emits `payload` and notifies with its text rendering.
    public init<P: Encodable & TextRenderable & Sendable>(_ payload: P, emitter: Emitter) {
        self.summary = payload.renderText()
        self.emit = { try emitter.emit(payload) }
    }
}

/// Runs a watch.
public enum WatchLoop {

    /// Polls until something fires (or for ever with `--keep`), saving the
    /// watch's memory after every look.
    ///
    /// - Parameters:
    ///   - tool: The tool's name: the memory's folder and the banner title.
    ///   - identity: What makes this watch this watch — the URL and rules,
    ///     not the timing flags. Its memory is keyed to it.
    ///   - options: The shared `watch` options.
    ///   - defaultEvery: The interval when `--every` is not given.
    ///   - service: Named in the "nothing fired" error.
    ///   - nothingMessage: What "nothing fired" means here ("No new items.").
    ///   - look: One look. Gets the memory to read and update; returns what
    ///     fired. Throwing on the first look ends the watch (a bad URL should
    ///     fail at once); later throws are reported and the watch carries on.
    public static func run(
        tool: String,
        identity: String,
        options: WatchOptions,
        defaultEvery: TimeInterval,
        service: String,
        nothingMessage: String = "Nothing fired.",
        look: (inout WatchMemory) async throws -> [WatchAlert]
    ) async throws {
        let store = WatchStore(tool: tool, identity: identity, name: options.state)
        if options.fresh { store.forget() }
        var memory = store.load()
        let interval = options.interval(default: defaultEvery)
        let deadline = options.timeout.flatMap(WatchDuration.seconds).map { Date().addingTimeInterval($0) }
        var fired = 0
        var firstLook = true

        while true {
            let alerts: [WatchAlert]
            do {
                alerts = try await look(&memory)
            } catch where !firstLook {
                let wait = backoff(after: error, interval: interval)
                warn("\(tool) watch: \(error.localizedDescription) — retrying in \(Int(wait))s")
                if try await sleepPastDeadline(wait, deadline) { break }
                continue
            }
            if memory.isFirstLook, alerts.isEmpty {
                warn("\(tool) watch: first look — what is there now is the baseline; later looks report what changes.")
            }
            memory.isFirstLook = false
            firstLook = false
            try? store.save(memory)

            for alert in alerts {
                try alert.emit()
                if options.notify { postNotification(alert.summary, title: tool) }
            }
            fired += alerts.count

            if options.once || (fired > 0 && !options.keep) { break }
            if try await sleepPastDeadline(interval, deadline) { break }
        }

        if fired == 0 {
            throw CLIError.notFound(
                options.once ? nothingMessage : nothingMessage.replacingOccurrences(of: ".", with: "") + " before --for ran out.",
                service: service)
        }
    }

    // MARK: Pieces

    /// A rate limit waits two intervals (at least a minute); anything else one.
    static func backoff(after error: Error, interval: TimeInterval) -> TimeInterval {
        if let cli = error as? CLIError, cli.code == .rateLimited { return max(interval * 2, 60) }
        return interval
    }

    /// Sleeps, or stops at the deadline. True when the deadline has passed.
    static func sleepPastDeadline(_ seconds: TimeInterval, _ deadline: Date?) async throws -> Bool {
        var wait = seconds
        if let deadline {
            let left = deadline.timeIntervalSinceNow
            if left <= 0 { return true }
            wait = min(wait, left)
        }
        try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        if let deadline, deadline.timeIntervalSinceNow <= 0 { return true }
        return false
    }

    static func warn(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    /// A Notification Center banner via osascript — no entitlement needed.
    public static func postNotification(_ text: String, title: String) {
        func quoted(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "display notification \(quoted(String(text.prefix(240)))) with title \(quoted(title))"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
