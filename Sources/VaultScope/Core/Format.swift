import Foundation

/// A monetary amount. The API sends decimal strings (`"5.99"`); numbers are accepted too.
struct Money: Decodable, Sendable, Hashable {
    var value: Decimal

    init(_ value: Decimal) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            self.value = Decimal(string: string, locale: Locale(identifier: "en_US_POSIX")) ?? 0
        } else if let double = try? container.decode(Double.self) {
            self.value = Decimal(string: String(double), locale: Locale(identifier: "en_US_POSIX")) ?? 0
        } else {
            self.value = 0
        }
    }

    var formatted: String {
        value.formatted(.currency(code: "EUR").locale(Locale.current))
    }
}

enum DateParsing {
    /// Parses the API's timestamps (`2026-12-16T09:00:00.123456Z`) and plain dates (`2026-12-16`).
    static func parse(_ raw: String) -> Date? {
        var text = raw
        // Drop fractional seconds; sub-second precision is irrelevant here.
        if let dot = text.firstIndex(of: ".") {
            let afterDot = text[text.index(after: dot)...]
            let digitCount = afterDot.prefix(while: { $0.isNumber }).count
            let rest = afterDot.dropFirst(digitCount)
            text = String(text[..<dot]) + String(rest)
        }
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime]
        if let date = full.date(from: text) { return date }

        let dateOnly = ISO8601DateFormatter()
        dateOnly.formatOptions = [.withFullDate]
        return dateOnly.date(from: text)
    }
}

extension Date {
    var shortDate: String {
        formatted(date: .abbreviated, time: .omitted)
    }

    var shortDateTime: String {
        formatted(date: .abbreviated, time: .shortened)
    }

    var relative: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

extension String {
    /// Title-cases a snake_case or kebab-case API value for display: `waiting_customer` → "Waiting Customer".
    var humanized: String {
        replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Int {
    /// Memory sizes given in MB, shown as "4 GB" or "512 MB".
    var megabytesText: String {
        self >= 1024 && self % 1024 == 0 ? "\(self / 1024) GB" : "\(self) MB"
    }
}
