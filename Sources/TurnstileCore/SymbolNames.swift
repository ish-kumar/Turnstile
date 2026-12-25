import Foundation

/// Filtering and searching the SF Symbol names the icon picker shows.
public enum SymbolNames {
    /// Suffixes macOS uses for right-to-left and other-script copies of a symbol ("0.circle.ar"); in a picker
    /// they look like duplicates. Taken from the names that exist both with and without the suffix.
    private static let localeSuffixes: Set<Substring> = [
        "ar", "hi", "rtl", "he", "ja", "th", "zh", "bn", "gu", "kn", "ko", "ml", "mni", "mr",
        "or", "pa", "sat", "te", "si", "ta", "el", "ru", "km", "my",
    ]

    public static func isLocaleVariant(_ name: String) -> Bool {
        guard name.contains("."), let last = name.split(separator: ".").last else { return false }
        return localeSuffixes.contains(last)
    }

    /// Names containing every word of `query`, ignoring case. An empty query keeps everything.
    public static func search(_ names: [String], _ query: String) -> [String] {
        let words = query.lowercased().split(separator: " ")
        return words.isEmpty ? names : names.filter { name in words.allSatisfy { name.contains($0) } }
    }
}
