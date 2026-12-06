import Foundation

/// Combines the published source collections into compact and human-readable JSON files.
enum DataMerger {
    /// Collections included in the published data bundle, in output order.
    static let directories = [
        "characters", "quests", "resources", "biomes", "realms", "poi", "universes", "redeemables"
    ]

    /// Loads, validates, and writes the combined data files from the current working directory.
    static func run() throws {
        var output: [String: Any] = ["version": versionStamp(), "release": releaseStamp()]
        for directory in directories {
            let records = try loadRecords(in: directory)
            output[directory] = records
        }

        try FileManager.default.createDirectory(atPath: "build", withIntermediateDirectories: true)
        let compact = try JSONSerialization.data(withJSONObject: output, options: [.fragmentsAllowed, .sortedKeys])
        let pretty = try JSONSerialization.data(
            withJSONObject: output,
            options: [.prettyPrinted, .fragmentsAllowed, .sortedKeys]
        )
        try write(compact, to: "build/data.json")
        try write(pretty, to: "build/data_pp.json")
    }

    /// Reads object records and rejects malformed records or repeated identifiers.
    private static func loadRecords(in directory: String) throws -> [[String: Any]] {
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let identifierKey = directory == "redeemables" ? "code" : "name"
        var identifiers: [String: String] = [:]
        var records: [[String: Any]] = []

        for url in urls {
            let data = try Data(contentsOf: url)
            guard let record = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw MergeError.invalidRecord(url.path)
            }
            guard let identifier = record[identifierKey] as? String, !identifier.isEmpty else {
                throw MergeError.missingIdentifier(identifierKey, url.path)
            }
            if let previous = identifiers[identifier] {
                throw MergeError.duplicateIdentifier(identifierKey, identifier, previous, url.path)
            }
            identifiers[identifier] = url.path
            records.append(record)
        }
        return records
    }

    /// Creates a UTC timestamp matching the original `Ymd.Hi` version format.
    private static func versionStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd.HHmm"
        return formatter.string(from: Date())
    }

    /// Creates a UTC ISO 8601 release timestamp with a trailing `Z`.
    private static func releaseStamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    /// Writes generated data atomically, reporting missing output directories clearly.
    private static func write(_ data: Data, to path: String) throws {
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

/// Errors raised when source records cannot be included in the generated bundle.
enum MergeError: LocalizedError {
    case invalidRecord(String)
    case missingIdentifier(String, String)
    case duplicateIdentifier(String, String, String, String)

    /// Describes the source file and validation problem for command-line reporting.
    var errorDescription: String? {
        switch self {
        case .invalidRecord(let path):
            return "Expected a JSON object in \(path)"
        case .missingIdentifier(let key, let path):
            return "Missing \(key) in \(path)"
        case .duplicateIdentifier(let key, let identifier, let first, let second):
            return "Duplicate \(key) '\(identifier)' in \(first) and \(second)"
        }
    }
}

do {
    try DataMerger.run()
} catch {
    fputs("\(error.localizedDescription)\n", stderr)
    exit(1)
}
