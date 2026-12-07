//
//  CLIRunner.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//
//  The entry point every tool in the family uses instead of `@main` on the
//  root command.
//
//  It exists for one reason. ArgumentParser exits **64** when it cannot parse
//  the arguments — the BSD `sysexits.h` value for a usage error. Our published
//  contract says usage errors are **2**, and `CLIError.usage` thrown from
//  inside a command does exit 2. So a tool answered the same mistake with two
//  different codes depending on which layer happened to notice it:
//
//      readable page.html --extract widgets   # our check      → 2
//      readable page.html --nonsense          # the parser's   → 64
//
//  A caller branching on `$?` cannot be expected to know where the check
//  lives. Exit codes are the one thing this family promises to keep stable, so
//  the parser's code is remapped onto ours rather than the other way round —
//  2 is what `describe --json`, every README and `CLIExitCode` already say.
//

import ArgumentParser
import Foundation

/// Runs a root command, normalising ArgumentParser's exit codes onto
/// ``CLIExitCode``.
public enum CLIRunner {

    /// Parses, dispatches and exits. Never returns.
    ///
    /// Replaces the `main()` that `@main` would synthesise:
    ///
    /// ```swift
    /// @main
    /// enum Main {
    ///     static func main() async { await CLIRunner.run(YTFetchCommand.self) }
    /// }
    /// ```
    ///
    /// `aliases` keeps an old command working after its verbs moved into
    /// this one: run under the name on the left, the words on the right go
    /// in front of what was typed. `["rec": ["record"]]` makes
    /// `rec window safari` parse as `shot record window safari`. The formula
    /// installs the old name as a symlink to the binary.
    public static func run<Root: ParsableCommand>(_ root: Root.Type, aliases: [String: [String]] = [:]) async -> Never {
        // A pipeline that stops reading — `tool … | head -1` — must end the
        // run cleanly, not kill it. Ignoring SIGPIPE turns the broken pipe
        // into an EPIPE that ``Terminal`` treats as a normal early exit 0;
        // the default disposition would end the process at 128+13, a code
        // outside the family's documented contract.
        signal(SIGPIPE, SIG_IGN)

        // A tool that holds its own privacy permissions runs as a copy that
        // answers for them; this process only waits for it. See
        // ``OwnsPrivacyPermissions``.
        if Root.self is OwnsPrivacyPermissions.Type { OwnPermissions.becomeResponsible() }

        do {
            var command = try root.parseAsRoot(aliasedArguments(aliases))

            // The Mac stays out of idle sleep for exactly as long as the
            // command runs — see ``KeepAwake`` for the measured reason. `mcp`
            // holds its own, per call, because it spends its life idle. A
            // command that throws ends the process, and that releases it too.
            let token = command is HoldsOwnPowerAssertion ? nil : KeepAwake.hold(KeepAwake.reason(
                tool: root.configuration.commandName ?? ProcessInfo.processInfo.processName,
                command: type(of: command).configuration.commandName
            ))

            // --read-only / CLIKIT_READ_ONLY. A ``CLICommand`` checks in its
            // own run(), which also covers MCP's in-process calls; this catches
            // the rest (auth, cache, a tool's plain ParsableCommand), before
            // they start. The refusal is a CLIError, reported below: exit 2.
            if !(command is any CLICommand) {
                try ReadOnlyMode.check(command)
            }

            // Mirrors AsyncParsableCommand.main(): a subcommand may be either
            // kind, and running an async one synchronously would skip its body.
            if var asyncCommand = command as? AsyncParsableCommand {
                try await asyncCommand.run()
            } else {
                try command.run()
            }
            token?.release()
            exit(CLIExitCode.ok.rawValue)
        } catch {
            // A CLIError thrown by a subcommand that is not a ``CLICommand``
            // (auth, describe, mcp) would otherwise fall through to
            // ArgumentParser's generic handler — struct dump, exit 1 — and
            // break the exit-code contract those commands document.
            if let cliError = error as? CLIError {
                exit(Emitter.report(cliError).rawValue)
            }

            // `--help` and `--version` arrive here as CleanExit and belong on
            // stdout with code 0; only genuine parse failures are remapped.
            if root.exitCode(for: error) == ExitCode.validationFailure {
                let message = root.fullMessage(for: error)
                if !message.isEmpty {
                    FileHandle.standardError.write(Data((message + "\n").utf8))
                }
                exit(CLIExitCode.usage.rawValue)
            }
            root.exit(withError: error)
        }
    }

    /// The arguments to parse: what was typed, with an alias's words in
    /// front when the binary runs under that alias's name.
    static func aliasedArguments(_ aliases: [String: [String]],
                                 arguments: [String] = CommandLine.arguments) -> [String] {
        let typed = Array(arguments.dropFirst())
        guard let invoked = arguments.first.map({ ($0 as NSString).lastPathComponent }),
              let prefix = aliases[invoked] else { return typed }
        return prefix + typed
    }
}
