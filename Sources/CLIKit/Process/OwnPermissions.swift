//
//  OwnPermissions.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//

import Darwin
import Foundation
import MachO
import Security

/// A root command that answers for its own privacy permissions (Contacts,
/// Calendars, Reminders, the microphone) instead of borrowing the app that
/// launched it.
///
/// macOS asks the *responsible* process for that kind of access, and for a
/// command-line tool that is whatever app started it. Terminal can be allowed.
/// The Claude desktop app cannot: it declares no use of contacts, so it is
/// refused without a prompt, and every tool it runs is refused with it. A tool
/// that conforms re-launches itself at start with responsibility disclaimed;
/// the copy is asked in its own name, with the usage sentence from its
/// embedded `__info_plist`, and appears in System Settings as itself.
///
/// It takes effect only in a build signed with a team (Developer ID):
///
/// - the grant then follows the team and identifier, not the build, so it
///   survives upgrades; an ad-hoc build would be a stranger every time;
/// - the signature must carry the matching hardened-runtime entitlement
///   (`com.apple.security.personal-information.addressbook` for Contacts, set
///   through `Scripts/signing.env`'s `ENTITLEMENTS`), or the request is
///   refused with no prompt at all.
///
/// A development build therefore behaves as before, borrowing Terminal's.
///
/// Not for a tool that also needs Full Disk Access (`imessage`, `calls`):
/// that cannot be requested, only granted by hand, and the tool would stop
/// inheriting the one its host app holds.
public protocol OwnsPrivacyPermissions {}

/// The re-launch behind ``OwnsPrivacyPermissions``.
public enum OwnPermissions {

    /// Set in the copy's environment so it does not re-launch again. Set it
    /// to anything beforehand to keep a run borrowing its host's permissions.
    public static let environmentKey = "ARRAYPRESS_OWN_PERMISSIONS"

    /// Re-launches this process with responsibility disclaimed and exits with
    /// the copy's status, or returns at once when that is not wanted or not
    /// possible: already the copy, not team-signed, or the system call is
    /// missing. Every failure leaves the tool running as it would have.
    public static func becomeResponsible() {
        guard getenv(environmentKey) == nil, isTeamSigned() else { return }

        typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
        // Not public API, so looked up rather than linked: RTLD_DEFAULT is -2.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim")
        else { return }
        let disclaim = unsafeBitCast(symbol, to: Disclaim.self)

        var attributes: posix_spawnattr_t?
        guard posix_spawnattr_init(&attributes) == 0 else { return }
        defer { posix_spawnattr_destroy(&attributes) }
        guard disclaim(&attributes, 1) == 0, let path = executablePath() else { return }

        setenv(environmentKey, "1", 1)
        var child: pid_t = 0
        guard posix_spawn(&child, path, nil, &attributes, CommandLine.unsafeArgv, environ) == 0 else {
            unsetenv(environmentKey)
            return
        }
        launchedCopy = child

        // Ctrl-C reaches the copy through the terminal's process group, so the
        // launcher ignores it and waits; a TERM or HUP aimed at the launcher
        // alone is passed on.
        signal(SIGINT, SIG_IGN)
        signal(SIGQUIT, SIG_IGN)
        signal(SIGTERM, passOn)
        signal(SIGHUP, passOn)

        var status: Int32 = 0
        while waitpid(child, &status, 0) == -1 {
            if errno != EINTR { exit(1) }
        }
        let signalNumber = status & 0x7f
        if signalNumber == 0 { exit((status >> 8) & 0xff) }
        // The copy died from a signal: end the same way, so the caller sees it.
        signal(signalNumber, SIG_DFL)
        raise(signalNumber)
        exit(128 + signalNumber)
    }

    /// Whether the running binary's signature names a team.
    static func isTeamSigned() -> Bool {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return false }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return false }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
            == errSecSuccess,
            let dictionary = information as? [String: Any],
            let team = dictionary[kSecCodeInfoTeamIdentifier as String] as? String
        else { return false }
        return !team.isEmpty
    }

    private static func executablePath() -> String? {
        var size: UInt32 = 0
        _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size) + 1)
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

nonisolated(unsafe) private var launchedCopy: pid_t = 0

private func passOn(_ signalNumber: Int32) {
    if launchedCopy > 0 { kill(launchedCopy, signalNumber) }
}
