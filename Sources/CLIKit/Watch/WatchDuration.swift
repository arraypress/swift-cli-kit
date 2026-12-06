//
//  WatchDuration.swift
//  CLIKit
//
//  Created by David Sherlock on 2026.
//

import Foundation

/// `--every` and `--timeout` values: `90`, `30s`, `5m`, `8h`, `2d`.
public enum WatchDuration {

    /// Seconds in `text`, or `nil` when it is not a positive duration.
    public static func seconds(_ text: String) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard let last = trimmed.last else { return nil }
        let (digits, scale): (Substring, Double) = switch last {
        case "s": (trimmed.dropLast(), 1)
        case "m": (trimmed.dropLast(), 60)
        case "h": (trimmed.dropLast(), 3_600)
        case "d": (trimmed.dropLast(), 86_400)
        default: (Substring(trimmed), 1)
        }
        guard let value = Double(digits), value.isFinite, value > 0 else { return nil }
        return value * scale
    }
}
