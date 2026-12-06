//
//  WatchOptions.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//

import ArgumentParser
import Foundation

/// The options every `watch` command shares.
///
/// ```swift
/// @OptionGroup var watch: WatchOptions
/// ```
public struct WatchOptions: ParsableArguments, Sendable {

    @Option(name: .long, help: ArgumentHelp("Time between checks: 30s, 5m, 1h.", valueName: "interval"))
    public var every: String?

    /// `--for`, not `--timeout`: tools that fetch already use `--timeout`
    /// for one request, and the two would collide.
    @Option(name: .customLong("for"), help: ArgumentHelp("Give up after watching this long: 30m, 8h, 2d. Default: never.", valueName: "duration"))
    public var timeout: String?

    @Flag(name: .long, help: "Check once and exit — 0 if something fired, 1 if not. For cron and agents.")
    public var once = false

    @Flag(name: .long, help: "Keep watching after something fires and report each new one.")
    public var keep = false

    @Flag(name: .long, help: "Also post a macOS notification for each alert.")
    public var notify = false

    @Option(name: .long, help: ArgumentHelp(
        "Name this watch's memory. By default it is keyed to what is watched, so the same command picks up where it left off.",
        valueName: "name"))
    public var state: String?

    @Flag(name: .long, help: "Forget what this watch has seen and start a fresh baseline.")
    public var fresh = false

    public init() {}

    /// Checks the shared options. Call from the command's `validate()`.
    ///
    /// - Parameter minimumEvery: The fastest polling the source tolerates.
    public func validate(minimumEvery: TimeInterval) throws {
        if let every {
            guard let seconds = WatchDuration.seconds(every) else {
                throw ValidationError("--every '\(every)' isn't a duration — e.g. 30s, 5m, 1h.")
            }
            if seconds < minimumEvery {
                throw ValidationError("--every must be at least \(Self.describe(minimumEvery)) for this source.")
            }
        }
        if let timeout, WatchDuration.seconds(timeout) == nil {
            throw ValidationError("--for '\(timeout)' isn't a duration — e.g. 30m, 8h, 2d.")
        }
        if once && keep { throw ValidationError("--once and --keep contradict each other.") }
        if once && timeout != nil { throw ValidationError("--once checks a single time; --for has nothing to limit.") }
        if once && every != nil { throw ValidationError("--once checks a single time; --every has nothing to space out.") }
    }

    /// The polling interval: `--every`, or the command's default.
    public func interval(default fallback: TimeInterval) -> TimeInterval {
        every.flatMap(WatchDuration.seconds) ?? fallback
    }

    static func describe(_ seconds: TimeInterval) -> String {
        if seconds >= 3_600, seconds.truncatingRemainder(dividingBy: 3_600) == 0 { return "\(Int(seconds / 3_600))h" }
        if seconds >= 60, seconds.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(seconds / 60))m" }
        return "\(Int(seconds))s"
    }
}
