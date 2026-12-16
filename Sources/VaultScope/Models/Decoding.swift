import Foundation

/// Tolerant field readers: a missing or oddly typed field falls back to a default
/// instead of failing the whole response.
extension KeyedDecodingContainer {
    func text(_ key: Key, _ fallback: String = "") -> String {
        (try? decodeIfPresent(String.self, forKey: key)) ?? fallback
    }

    func optionalText(_ key: Key) -> String? {
        let value = (try? decodeIfPresent(String.self, forKey: key)) ?? nil
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    func flag(_ key: Key, _ fallback: Bool = false) -> Bool {
        (try? decodeIfPresent(Bool.self, forKey: key)) ?? fallback
    }

    func number(_ key: Key) -> Int? {
        if let value = (try? decodeIfPresent(Int.self, forKey: key)) ?? nil { return value }
        if let value = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil { return Int(value) }
        return nil
    }

    func timestamp(_ key: Key) -> Date? {
        (try? decodeIfPresent(Date.self, forKey: key)) ?? nil
    }

    func amount(_ key: Key) -> Money {
        ((try? decodeIfPresent(Money.self, forKey: key)) ?? nil) ?? Money(0)
    }

    func list<T: Decodable>(_ type: T.Type, _ key: Key) -> [T] {
        (try? decodeIfPresent([T].self, forKey: key)) ?? []
    }

    func json(_ key: Key) -> JSONValue {
        (try? decodeIfPresent(JSONValue.self, forKey: key)) ?? .null
    }
}
