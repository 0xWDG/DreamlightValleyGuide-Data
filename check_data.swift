import Foundation

/// Validates source records and applies the same small repairs as the former PHP utility.
enum DataChecker {
    /// Directories whose JSON records are checked and the keys required in each record.
    static let requiredKeys: [String: [String]] = [
        "biomes": ["name", "description", "price", "characters"],
        "characters": ["name", "origin", "house", "description"],
        "poi": ["name", "description"],
        "quests": ["name", "quests"],
        "resources": ["name", "description", "price", "found"],
        "redeemables": ["code", "description", "items", "validy"],
        "universes": ["name", "description"],
        "realms": ["name", "price", "characters"]
    ]

    /// Runs validation from the current working directory.
    ///
    /// - Parameter opensEditor: Whether to open affected records with the `code` command.
    /// - Returns: A process status of 1 when required keys are missing, otherwise 0.
    static func run(opensEditor: Bool) -> Int32 {
        var warnings = 0
        var errors = 0

        for (directory, keys) in requiredKeys {
            let files = jsonFiles(in: directory)
            for file in files {
                let result = check(file, directory: directory, keys: keys, opensEditor: opensEditor)
                warnings += result.warnings
                errors += result.errors
            }
        }

        print("Check completed.")
        print("Total data warnings found: \(warnings)")
        print("Total data errors found: \(errors)")
        return errors > 0 ? 1 : 0
    }

    /// Validates one source file and applies the legacy repair rules when needed.
    ///
    /// - Parameters:
    ///   - file: Path to the JSON record being checked.
    ///   - directory: Collection name, used to select collection-specific rules.
    ///   - keys: Required fields for this collection.
    ///   - opensEditor: Whether to open affected records with VS Code.
    /// - Returns: Warning and error counts produced by this record.
    private static func check(
        _ file: String,
        directory: String,
        keys: [String],
        opensEditor: Bool
    ) -> (warnings: Int, errors: Int) {
        guard let contents = try? String(contentsOf: URL(fileURLWithPath: file), encoding: .utf8),
              let data = contents.data(using: .utf8),
              let decoded = try? JSONSerialization.jsonObject(with: data),
              var record = decoded as? [String: Any] else {
            open(file, enabled: opensEditor)
            print("Error decoding JSON from file: \(file)")
            return (0, 0)
        }

        if let found = record["found"] as? [[Any]], let first = found.first {
            print("Found is array in array in file: \(file), autofixing")
            record["found"] = first
            write(record, to: file)
            return (0, 0)
        }
        if ["biomes", "resources"].contains(directory), !isNumeric(record["price"]) {
            record["price"] = Int(String(describing: record["price"] ?? "")) ?? 0
            write(record, to: file)
            print("# Error: 'price' is not numeric in file: \(file), Tried to autocorrect")
            return (1, 0)
        }
        if directory == "resources", record["rarity"] == nil {
            record["rarity"] = "none"
            write(record, to: file)
            print("# Error: 'rarity' is missing in file: \(file), Tried to autocorrect")
            return (1, 0)
        }

        return checkRequiredKeys(keys, in: &record, file: file, opensEditor: opensEditor)
    }

    /// Checks required fields and preserves the existing autofix and reporting behavior.
    private static func checkRequiredKeys(
        _ keys: [String],
        in record: inout [String: Any],
        file: String,
        opensEditor: Bool
    ) -> (warnings: Int, errors: Int) {
        var warnings = 0
        var errors = 0
        for key in keys {
            guard let value = record[key], !(value is NSNull) else {
                record["description"] = ""
                write(record, to: file)
                print("# Warning: Missing '\(key)' key in file: \(file) (autofix)")
                open(file, enabled: opensEditor)
                errors += 1
                continue
            }
            if !["found", "house"].contains(key), let string = value as? String, string.isEmpty {
                print("# Warning: '\(key)' key is empty in file: \(file)")
                open(file, enabled: opensEditor)
                warnings += 1
            }
        }
        return (warnings, errors)
    }

    /// Finds JSON files in a collection, sorted in a case-insensitive natural order.
    private static func jsonFiles(in directory: String) -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: directory), includingPropertiesForKeys: nil
        )) ?? []
        return urls.filter { $0.pathExtension == "json" }
            .map(\.path)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Tests whether a JSON value corresponds to a numeric PHP value.
    private static func isNumeric(_ value: Any?) -> Bool {
        guard let value, !(value is NSNull) else { return false }
        if value is NSNumber { return true }
        guard let string = value as? String else { return false }
        return Double(string) != nil
    }

    /// Writes a record using the pretty JSON layout used by the repair workflow.
    private static func write(_ record: [String: Any], to path: String) {
        do {
            let data = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted])
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            fputs("Unable to write \(path): \(error.localizedDescription)\n", stderr)
        }
    }

    /// Opens a record with VS Code when the caller requested editor integration.
    private static func open(_ path: String, enabled: Bool) {
        guard enabled else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["code", path]
        try? process.run()
    }
}

exit(DataChecker.run(opensEditor: CommandLine.arguments.dropFirst().first == "fix"))
