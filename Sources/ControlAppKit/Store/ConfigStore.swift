import Foundation

/// Everything the app persists: the context tree, rules, actions and preferences.
public struct Configuration: Hashable, Sendable {
    public var contexts: [ContextItem]
    public var rules: [Rule]
    public var actions: [ActionItem]
    public var settings: Settings

    public init(
        contexts: [ContextItem] = [],
        rules: [Rule] = [],
        actions: [ActionItem] = [],
        settings: Settings = Settings()
    ) {
        self.contexts = contexts
        self.rules = rules
        self.actions = actions
        self.settings = settings
    }
}

/// One JSON file of the storage layout.
public enum ConfigFile: String, CaseIterable, Hashable, Sendable {
    case contexts
    case rules
    case actions
    case settings

    public var fileName: String { "\(rawValue).json" }
}

/// A file that could not be decoded. The original was moved to `backupURL` and defaults were used instead.
public struct ConfigLoadError: Error, Hashable, Sendable {
    public var file: ConfigFile
    /// `nil` if moving the corrupt file aside failed as well.
    public var backupURL: URL?
    public var message: String

    public init(file: ConfigFile, backupURL: URL?, message: String) {
        self.file = file
        self.backupURL = backupURL
        self.message = message
    }
}

/// Outcome of `ConfigStore.load()`: always a usable configuration, plus any per-file problems.
public struct ConfigLoadResult: Hashable, Sendable {
    public var configuration: Configuration
    public var errors: [ConfigLoadError]

    public init(configuration: Configuration, errors: [ConfigLoadError] = []) {
        self.configuration = configuration
        self.errors = errors
    }
}

/// Reads and writes `{contexts,rules,actions,settings}.json` in a directory.
///
/// - A missing file yields its default (empty list / `Settings()`), silently.
/// - An unreadable or undecodable file yields its default, is renamed to `<name>.json.bak`
///   (replacing an older backup) and is reported in `ConfigLoadResult.errors`.
/// - A save encodes and writes all four files to temporary files first and only then renames them into
///   place, so a failure while encoding or writing leaves the previous save untouched.
public struct ConfigStore: Sendable {
    /// `~/Library/Application Support/ControlApp`.
    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("ControlApp", isDirectory: true)
    }

    public let directory: URL

    public init(directory: URL = ConfigStore.defaultDirectory) {
        self.directory = directory
    }

    public func url(for file: ConfigFile) -> URL {
        directory.appendingPathComponent(file.fileName)
    }

    public func load() -> ConfigLoadResult {
        var errors: [ConfigLoadError] = []
        let configuration = Configuration(
            contexts: read([ContextItem].self, from: .contexts, default: [], errors: &errors),
            rules: read([Rule].self, from: .rules, default: [], errors: &errors),
            actions: read([ActionItem].self, from: .actions, default: [], errors: &errors),
            settings: read(Settings.self, from: .settings, default: Settings(), errors: &errors)
        )
        return ConfigLoadResult(configuration: configuration, errors: errors)
    }

    /// Writes all four files, creating the directory if needed. Nothing is replaced unless every file
    /// could be encoded and written; the renames then run back to back, contexts last.
    public func save(_ configuration: Configuration) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let payloads: [(file: ConfigFile, data: Data)] = [
            (.rules, try encode(configuration.rules)),
            (.actions, try encode(configuration.actions)),
            (.settings, try encode(configuration.settings)),
            (.contexts, try encode(configuration.contexts)),
        ]
        let suffix = ".tmp-\(UUID().uuidString)"
        var staged: [(temporary: URL, destination: URL)] = []
        defer {
            // Temporary files still present were not renamed.
            for entry in staged {
                try? fm.removeItem(at: entry.temporary)
            }
        }
        for payload in payloads {
            let destination = url(for: payload.file)
            let temporary = directory.appendingPathComponent(payload.file.fileName + suffix)
            staged.append((temporary, destination))
            try payload.data.write(to: temporary)
        }
        for entry in staged {
            // rename(2) replaces the destination atomically.
            guard rename(entry.temporary.path, entry.destination.path) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [
                    NSFilePathErrorKey: entry.destination.path,
                    NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(errno)),
                ])
            }
        }
    }

    private func read<T: Decodable>(
        _ type: T.Type,
        from file: ConfigFile,
        default defaultValue: T,
        errors: inout [ConfigLoadError]
    ) -> T {
        let fileURL = url(for: file)
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return defaultValue }
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            errors.append(ConfigLoadError(
                file: file,
                backupURL: moveAside(fileURL),
                message: String(describing: error)
            ))
            return defaultValue
        }
    }

    /// Renames a corrupt file to `<name>.bak`, replacing any older backup. Returns `nil` on failure.
    private func moveAside(_ fileURL: URL) -> URL? {
        let backupURL = fileURL.appendingPathExtension("bak")
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: backupURL.path) {
                try fm.removeItem(at: backupURL)
            }
            try fm.moveItem(at: fileURL, to: backupURL)
            return backupURL
        } catch {
            return nil
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }
}
