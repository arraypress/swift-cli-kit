//
//  BatchFailuresTests.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//
//  The property under test: a batch never exits 0 over an input it dropped,
//  and still shows the inputs it did.
//

import XCTest
@testable import CLIKit

final class BatchFailuresTests: XCTestCase {

    private struct NotAudio: Error, CLIErrorConvertible {
        var cliErrorCode: CLIError.Code { .parseFailure }
    }

    // MARK: - Recording

    func testOneInputAloneThrowsItsFailureAtOnce() {
        var failures = BatchFailures(total: 1)
        XCTAssertThrowsError(try failures.record(.notFound("song.wav: no such file"), quiet: true)) { error in
            XCTAssertEqual((error as? CLIError)?.message, "song.wav: no such file")
        }
        XCTAssertTrue(failures.isEmpty, "a run of one has nothing to collect")
    }

    func testABatchRecordsEachFailureNamingItsInput() throws {
        var failures = BatchFailures(total: 3, service: "aud")
        try failures.record(NotAudio(), input: "a.wav", quiet: true)
        try failures.record(.upstream("b.wav: the GPU disagreed"), quiet: true)
        XCTAssertEqual(failures.count, 2)
        XCTAssertTrue(failures.failures[0].message.hasPrefix("a.wav: "), failures.failures[0].message)
        XCTAssertEqual(failures.failures[0].code, .parseFailure, "a library error keeps the code it names")
    }

    // MARK: - The error the run ends with

    func testNothingFailedIsNoError() {
        XCTAssertNil(BatchFailures(total: 3).error(succeeded: 3, verb: "cleaned"))
    }

    func testSomeFailedNamesEachAndSaysTheRestWereDone() throws {
        var failures = BatchFailures(total: 3, service: "aud")
        try failures.record(.upstream("b.wav: too loud"), quiet: true)
        let error = try XCTUnwrap(failures.error(succeeded: 2, verb: "cleaned"))
        XCTAssertEqual(error.message, "1 of 3 could not be cleaned: b.wav: too loud")
        XCTAssertEqual(error.hint, "the other 2 were cleaned; run the failed file again on its own")
        XCTAssertEqual(error.code, .upstream)
        XCTAssertEqual(error.service, "aud")
    }

    func testTheHintCountsOneAndSeveralInPlainEnglish() throws {
        var failures = BatchFailures(total: 3, noun: "text")
        try failures.record(.upstream("a: x"), quiet: true)
        try failures.record(.upstream("b: y"), quiet: true)
        XCTAssertEqual(failures.error(succeeded: 1, verb: "embedded")?.hint,
                       "the other text was embedded; run each failed text again on its own")
    }

    func testOneKindOfFailureKeepsItsCodeAndAMixtureIsUpstream() throws {
        var same = BatchFailures(total: 3)
        try same.record(NotAudio(), input: "a.txt", quiet: true)
        try same.record(NotAudio(), input: "b.txt", quiet: true)
        XCTAssertEqual(same.error(succeeded: 1, verb: "split")?.code, .parseFailure)

        var mixed = same
        try mixed.record(.notFound("c.wav: gone"), quiet: true)
        XCTAssertEqual(mixed.error(succeeded: 0, verb: "split")?.code, .upstream)
    }

    func testNothingDoneSaysSoWithEveryReason() throws {
        var failures = BatchFailures(total: 2)
        try failures.record(.notFound("a.png: no person found"), quiet: true)
        try failures.record(.notFound("b.png: no person found"), quiet: true)
        let error = try XCTUnwrap(failures.error(succeeded: 0, verb: "cut out"))
        XCTAssertEqual(error.message, "Nothing could be cut out: a.png: no person found; b.png: no person found")
        XCTAssertEqual(error.code, .notFound)
    }

    // MARK: - Finishing

    func testFinishEmitsTheRowsThenThrows() throws {
        var failures = BatchFailures(total: 2)
        try failures.record(.upstream("b.wav: x"), quiet: true)
        var emitted = false
        XCTAssertThrowsError(try failures.finish(succeeded: 1, verb: "split") { emitted = true })
        XCTAssertTrue(emitted, "the rows that were made still reach stdout")
    }

    func testFinishWithNothingDoneEmitsNothing() throws {
        var failures = BatchFailures(total: 2)
        try failures.record(.upstream("a.wav: x"), quiet: true)
        try failures.record(.upstream("b.wav: x"), quiet: true)
        var emitted = false
        XCTAssertThrowsError(try failures.finish(succeeded: 0, verb: "split") { emitted = true })
        XCTAssertFalse(emitted)
    }

    func testFinishWithNoFailuresJustEmits() throws {
        var emitted = false
        try BatchFailures(total: 2).finish(succeeded: 2, verb: "split") { emitted = true }
        XCTAssertTrue(emitted)
    }
}
