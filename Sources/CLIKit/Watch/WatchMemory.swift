//
//  WatchMemory.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//

import CryptoKit
import Foundation

/// What a watch remembers between polls — and between runs.
///
/// Saved under `$XDG_STATE_HOME/arraypress/<tool>/watch/<key>.json`, where
/// the key is the watch's own identity (what it watches, under which rules),
/// so running the same command again — from cron, say, with `--once` —
/// picks up where the last run left off and reports only what is new.
///
/// Three things are kept, each by a string key the watch chooses:
/// - ``seen``: items already reported or already there (feed entries,
///   filings, messages) — for "tell me about new ones".
/// - ``values``: the last value of something (a page's text, a price) — for
///   "tell me when it changes".
/// - ``met``: conditions true at the last look — so a condition fires when
///   it *becomes* true, not on every poll while it stays true.
public struct WatchMemory: Codable, Sendable, Equatable {

    public var seen: Set<String> = []
    public var values: [String: String] = [:]
    public var met: Set<String> = []

    /// Whether this watch had never run before this process loaded it. A
    /// first look sets the baseline: what is already there is not news.
    public internal(set) var isFirstLook: Bool = true

    private enum CodingKeys: String, CodingKey { case seen, values, met }

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seen = try c.decodeIfPresent(Set<String>.self, forKey: .seen) ?? []
        values = try c.decodeIfPresent([String: String].self, forKey: .values) ?? [:]
        met = try c.decodeIfPresent(Set<String>.self, forKey: .met) ?? []
        isFirstLook = false
    }

    // MARK: Helpers

    /// The items in `keys` not seen before, in the order given; all of them
    /// are then remembered. On a first look nothing is new — they are the
    /// baseline — unless `reportFirstLook` is set.
    public mutating func unseen(_ keys: [String], reportFirstLook: Bool = false) -> [String] {
        let fresh = (isFirstLook && !reportFirstLook) ? [] : keys.filter { !seen.contains($0) }
        seen.formUnion(keys)
        return fresh
    }

    /// Records `value` under `key` and returns the previous one when it
    /// differs. The first value recorded is the baseline, not a change.
    public mutating func changed(_ key: String, to value: String) -> String?? {
        let previous = values[key]
        values[key] = value
        guard let previous else { return nil }
        return previous == value ? nil : .some(previous)
    }

    /// Records whether the condition `key` holds and returns true when it has
    /// just become true. A condition already true on a first look counts —
    /// "is the price below 100?" is worth an answer the first time asked.
    public mutating func becameTrue(_ key: String, _ isTrue: Bool) -> Bool {
        defer { if isTrue { met.insert(key) } else { met.remove(key) } }
        return isTrue && !met.contains(key)
    }

    /// Keeps `seen` from growing for ever: only keys still present upstream
    /// (`current`) plus up to `limit` others are kept.
    public mutating func trimSeen(keeping current: [String], limit: Int = 5_000) {
        guard seen.count > limit else { return }
        let keep = Set(current)
        let extra = seen.subtracting(keep).sorted().suffix(max(0, limit - keep.count))
        seen = keep.union(extra)
    }
}

/// Where a watch's memory lives.
public struct WatchStore: Sendable {

    public let url: URL

    /// The store for `tool`'s watch identified by `identity` — or by `name`
    /// when the caller chose one with `--state`.
    public init(tool: String, identity: String, name: String? = nil) {
        let file: String
        if let name, !name.isEmpty {
            file = name.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "-" }.reduce("") { $0 + String($1) }
        } else {
            let digest = SHA256.hash(data: Data(identity.utf8))
            file = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        }
        url = XDG.stateHome
            .appendingPathComponent("arraypress/\(tool)/watch", isDirectory: true)
            .appendingPathComponent(file + ".json")
    }

    /// The saved memory, or a fresh one (a first look) when there is none or
    /// it cannot be read.
    public func load() -> WatchMemory {
        guard let data = try? Data(contentsOf: url),
              let memory = try? JSONDecoder().decode(WatchMemory.self, from: data) else { return WatchMemory() }
        return memory
    }

    public func save(_ memory: WatchMemory) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(memory).write(to: url, options: .atomic)
    }

    public func forget() {
        try? FileManager.default.removeItem(at: url)
    }
}
