import Foundation

/// English-first full-text tokenization that also indexes CJK, kana and Hangul.
///
/// Latin letters and digits become words. Case, width and diacritics are folded so
/// "Family", "Ｆａｍｉｌｙ" and "café" share tokens with "family" and "cafe".
/// Each Han, kana or Hangul scalar becomes its own token. A query of two or more
/// of those tokens is a phrase, so "北京" matches adjacent characters and "北家" does not.
/// SQLite FTS5 then only has to tokenize on spaces (`unicode61`). An Android client
/// can apply the same steps before FTS.
public enum SearchText {
    public static func tokens(in text: String) -> [String] {
        var tokens: [String] = []
        var word = ""
        func flush() {
            if !word.isEmpty {
                tokens.append(word)
                word = ""
            }
        }
        for scalar in fold(text).unicodeScalars {
            if isUnigram(scalar) {
                flush()
                tokens.append(String(scalar))
            } else if isWord(scalar) {
                word.append(Character(scalar))
            } else {
                flush()
            }
        }
        flush()
        return tokens
    }

    public static func indexBody(_ parts: [String]) -> String {
        tokens(in: parts.joined(separator: "\n")).joined(separator: " ")
    }

    /// An FTS5 MATCH expression, or nil when the query has no searchable tokens.
    /// The string is built only from folded tokens. It is never the raw user text.
    public static func matchExpression(_ query: String) -> String? {
        let groups = groups(in: query)
        if groups.isEmpty { return nil }
        return groups.map(\.fts).joined(separator: " AND ")
    }

    public static func matches(indexedBody: String, query: String) -> Bool {
        let groups = groups(in: query)
        if groups.isEmpty { return true }
        let bodyTokens = tokens(in: indexedBody)
        return groups.allSatisfy { $0.matches(bodyTokens) }
    }

    public static func fold(_ text: String) -> String {
        var scalars: [Unicode.Scalar] = []
        scalars.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            if scalar.properties.canonicalCombiningClass.rawValue != 0 { continue }
            var value = scalar.value
            if (0xFF01...0xFF5E).contains(value) {
                value -= 0xFEE0
            }
            guard var out = Unicode.Scalar(value) else { continue }
            if (65...90).contains(out.value) {
                out = Unicode.Scalar(out.value + 32)!
            } else if out.properties.isAlphabetic {
                let lowered = String(out).lowercased()
                if lowered.unicodeScalars.count == 1, let only = lowered.unicodeScalars.first {
                    out = only
                }
            }
            scalars.append(out)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    public static func isUnigram(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isIdeographic { return true }
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F:
            return true
        default:
            return false
        }
    }

    private static func isWord(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    private struct Group {
        enum Kind { case phrase, prefix, exact }
        var kind: Kind
        var tokens: [String]

        var fts: String {
            switch kind {
            case .phrase, .exact:
                return "\"" + tokens.joined(separator: " ") + "\""
            case .prefix:
                return tokens[0] + "*"
            }
        }

        func matches(_ body: [String]) -> Bool {
            switch kind {
            case .exact:
                return body.contains(tokens[0])
            case .prefix:
                return body.contains { $0.hasPrefix(tokens[0]) }
            case .phrase:
                let width = tokens.count
                guard body.count >= width else { return false }
                if width == 1 { return body.contains(tokens[0]) }
                for index in 0...(body.count - width) {
                    if Array(body[index..<(index + width)]) == tokens { return true }
                }
                return false
            }
        }
    }

    private static func groups(in query: String) -> [Group] {
        var groups: [Group] = []
        var phrase: [String] = []
        func flushPhrase() {
            if phrase.isEmpty { return }
            groups.append(Group(kind: .phrase, tokens: phrase))
            phrase = []
        }
        for token in tokens(in: query) {
            if token.unicodeScalars.count == 1, let scalar = token.unicodeScalars.first, isUnigram(scalar) {
                phrase.append(token)
                continue
            }
            flushPhrase()
            let keyword = ["and", "or", "not", "near"].contains(token)
            if keyword || token.allSatisfy(\.isNumber) || token.count < 2 {
                groups.append(Group(kind: .exact, tokens: [token]))
            } else if token.allSatisfy({ $0.isLetter || $0.isNumber }) {
                groups.append(Group(kind: .prefix, tokens: [token]))
            } else {
                groups.append(Group(kind: .exact, tokens: [token]))
            }
        }
        flushPhrase()
        return groups
    }
}

public enum TagIdentity {
    public static func displayName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Stable identity key. CJK names are space-separated scalars so every device agrees.
    public static func normalize(_ name: String) -> String {
        SearchText.tokens(in: name).joined(separator: " ")
    }

    public static func id(groupID: UUID, kind: TagKind, normalized: String) -> UUID {
        UUIDv5.make(namespace: groupID, name: "kinlofolio.tag/\(kind.rawValue)/\(normalized)")
    }
}
