//
//  BatchFailures.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//
//  The inputs of a batch that failed, and the error the run ends with.
//
//  A bulk command keeps going past one bad file — losing the other thirty-nine
//  to it would be worse. Most bulk tools did that the same way: warn
//  `song.wav: … — skipped`, `continue`, exit 0. The warning is silenced by
//  `--quiet`, which is how agents run these tools, so under `--quiet --json`
//  the failed file vanished from the results and the run reported success.
//  The rule lives here once: the rows that were made are still emitted, then
//  the run fails, naming every input that did not make it.
//

import Foundation

/// The inputs of a batch that failed, and the error the run ends with.
///
/// ```swift
/// var failures = BatchFailures(total: urls.count, service: "aud")
/// for url in urls {
///     do { rows.append(try await clean(url)) }
///     catch { try failures.record(error, input: url.lastPathComponent, quiet: common.quiet) }
/// }
/// try failures.finish(rows, emitter: common.emitter, verb: "cleaned")
/// ```
///
/// A run of one input throws that input's failure at once, as it always did:
/// it is the whole request. In a batch each failure is recorded with a warning
/// for the person watching, the rows that were made are emitted, and then the
/// run throws one ``CLIError`` naming each failed input and why. That goes to
/// stderr, is not silenced by `--quiet`, and exits non-zero:
///
/// - with the failures' own code when they all share one (a folder of files
///   that are not audio is `6`, not worth retrying); a mixture is `5`;
/// - as "Nothing could be cleaned: …" when no input succeeded.
public struct BatchFailures: Sendable {

    /// How many inputs the batch has.
    public let total: Int

    /// What one input is called in the hint: `"file"`, `"text"`, `"line"`.
    public let noun: String

    /// The service the summary error names.
    public let service: String?

    /// Each failure, in the order recorded. Each message names its input.
    public private(set) var failures: [CLIError] = []

    /// A batch of `total` inputs, none failed yet.
    ///
    /// - Parameters:
    ///   - total: How many inputs the run has. One makes ``record(_:quiet:)``
    ///     throw instead of recording.
    ///   - noun: What one input is called, for the hint.
    ///   - service: The service the summary error names.
    public init(total: Int, noun: String = "file", service: String? = nil) {
        self.total = total
        self.noun = noun
        self.service = service
    }

    /// Whether nothing has failed.
    public var isEmpty: Bool { failures.isEmpty }

    /// How many inputs have failed.
    public var count: Int { failures.count }

    // MARK: Recording

    /// Records one input's failure — or, when the run has only one input,
    /// throws it.
    ///
    /// The message should already name the input (`song.wav: not audio`);
    /// ``record(_:input:quiet:)`` does that for an error that does not.
    /// Unless `quiet`, a `warning: song.wav: not audio — skipped` line is
    /// written as it happens, for the person watching.
    ///
    /// - Parameters:
    ///   - failure: The input's failure, its message naming the input.
    ///   - quiet: Whether `--quiet` was passed.
    /// - Throws: `failure` itself, when ``total`` is one or less.
    public mutating func record(_ failure: CLIError, quiet: Bool) throws {
        guard total > 1 else { throw failure }
        if !quiet { Terminal.warn(failure.message + " — skipped") }
        failures.append(failure)
    }

    /// Records any error as `input`'s failure, or throws it for a run of one.
    ///
    /// The error is classified by ``CLIError/wrapping(_:service:)`` — a
    /// ``CLIErrorConvertible`` library error keeps its own code — and its
    /// message is prefixed with the input's name.
    ///
    /// - Parameters:
    ///   - error: Why the input failed.
    ///   - input: The input's name as the person knows it, usually the file's
    ///     `lastPathComponent`.
    ///   - quiet: Whether `--quiet` was passed.
    public mutating func record(_ error: Error, input: String, quiet: Bool) throws {
        try record(CLIError.wrapping(error, service: service).prefixed(input), quiet: quiet)
    }

    // MARK: Ending the run

    /// The error the run ends with, or `nil` when nothing failed.
    ///
    /// Pure, for tests and for a tool that reports in its own way.
    ///
    /// - Parameters:
    ///   - succeeded: How many inputs were done.
    ///   - verb: What was done to them, as a past participle: `"cleaned"`.
    public func error(succeeded: Int, verb: String) -> CLIError? {
        guard let first = failures.first else { return nil }
        let reasons = failures.map(\.message).joined(separator: "; ")
        // One kind of failure keeps its own code; a mixture is upstream.
        let code = failures.allSatisfy { $0.code == first.code } ? first.code : .upstream
        guard succeeded > 0 else {
            return CLIError(code: code, message: "Nothing could be \(verb): " + reasons, service: service)
        }
        let others = succeeded == 1 ? "the other \(noun) was \(verb)" : "the other \(succeeded) were \(verb)"
        let again = failures.count == 1 ? "the failed \(noun)" : "each failed \(noun)"
        return CLIError(code: code, message: "\(failures.count) of \(total) could not be \(verb): " + reasons,
                        hint: "\(others); run \(again) again on its own", service: service)
    }

    /// Emits what was done, then throws when anything failed.
    ///
    /// `emit` runs unless nothing succeeded and something failed: then there
    /// is nothing to show, and the error says so.
    ///
    /// - Parameters:
    ///   - succeeded: How many inputs were done.
    ///   - verb: What was done to them, as a past participle: `"indexed"`.
    ///   - emit: Writes the results — rows, or a summary.
    /// - Throws: ``error(succeeded:verb:)`` when it is not `nil`, after `emit`.
    public func finish(succeeded: Int, verb: String, emit: () throws -> Void) throws {
        let failure = error(succeeded: succeeded, verb: verb)
        if succeeded > 0 || failure == nil { try emit() }
        if let failure { throw failure }
    }

    /// Emits the rows that were made, then throws when any input failed.
    ///
    /// - Parameters:
    ///   - rows: One per input done.
    ///   - emitter: The run's emitter.
    ///   - verb: What was done, as a past participle: `"cleaned"`.
    public func finish<T: Encodable & TextRenderable>(_ rows: [T], emitter: Emitter, verb: String) throws {
        try finish(succeeded: rows.count, verb: verb) { try emitter.emitAll(rows) }
    }

    /// Emits the rows that were made — as a table on a terminal — then
    /// throws when any input failed.
    ///
    /// - Parameters:
    ///   - rows: One per input done.
    ///   - emitter: The run's emitter.
    ///   - verb: What was done, as a past participle: `"cleaned"`.
    public func finish<T: Encodable & TableRenderable>(_ rows: [T], emitter: Emitter, verb: String) throws {
        try finish(succeeded: rows.count, verb: verb) { try emitter.emitAll(rows) }
    }
}
