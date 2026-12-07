//
//  RunnerAliasTests.swift
//  CLIKit
//
//  An alias puts its words in front only when the binary runs under its
//  name, wherever that name lives on disk.
//

import Testing
@testable import CLIKit

@Suite struct RunnerAliasTests {

    let aliases = ["rec": ["record"]]

    @Test func anAliasPutsItsWordsFirst() {
        #expect(CLIRunner.aliasedArguments(aliases, arguments: ["/opt/homebrew/bin/rec", "window", "safari"])
                == ["record", "window", "safari"])
    }

    @Test func theRealNameParsesWhatWasTyped() {
        #expect(CLIRunner.aliasedArguments(aliases, arguments: ["/opt/homebrew/bin/shot", "window", "safari"])
                == ["window", "safari"])
    }

    @Test func noAliasesChangeNothing() {
        #expect(CLIRunner.aliasedArguments([:], arguments: ["rec", "--help"]) == ["--help"])
    }
}
