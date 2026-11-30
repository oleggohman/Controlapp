import Foundation
import Testing
@testable import ControlAppKit

@Suite("JSON config store")
struct ConfigStoreTests {
    /// Fresh, unique directory under the system temp dir; removed by the caller.
    private func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ConfigStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func sampleConfiguration() -> Configuration {
        let home = ContextItem(name: "Home", iconColor: .purple)
        let office = ContextItem(parentID: home.id, name: "Office")
        var settings = Settings()
        settings.minimumConfidence = 0.6
        settings.defaultContextID = home.id
        settings.enabledSources = [SourceID("wifi")]
        return Configuration(
            contexts: [home, office],
            rules: [Rule(type: RuleType("wifi"), parameter: ["ssid": "HomeNet"], contextID: home.id, confidence: 0.9)],
            actions: [ActionItem(type: ActionType("openURL"), parameter: ["url": "https://example.com"],
                                 contextID: office.id, when: .both, delay: 3)],
            settings: settings
        )
    }

    @Test("Saved configuration loads back unchanged without errors")
    func roundTrip() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(directory: dir)
        let config = sampleConfiguration()

        try store.save(config)
        let result = store.load()

        #expect(result.configuration == config)
        #expect(result.errors.isEmpty)
        for file in ConfigFile.allCases {
            #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(file.fileName).path))
        }
    }

    @Test("Save creates the directory and overwrites earlier contents")
    func saveOverwrites() throws {
        let dir = makeTempDir().appendingPathComponent("nested", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        let store = ConfigStore(directory: dir)

        try store.save(sampleConfiguration())
        try store.save(Configuration())

        #expect(store.load().configuration == Configuration())
    }

    @Test("Missing directory loads defaults without errors")
    func missingDirectory() {
        let dir = makeTempDir()
        let result = ConfigStore(directory: dir).load()

        #expect(result.configuration == Configuration())
        #expect(result.configuration.settings == Settings())
        #expect(result.errors.isEmpty)
    }

    @Test("Missing single file falls back to its default only")
    func missingSingleFile() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(directory: dir)
        let config = sampleConfiguration()
        try store.save(config)
        try FileManager.default.removeItem(at: dir.appendingPathComponent(ConfigFile.rules.fileName))

        let result = store.load()

        var expected = config
        expected.rules = []
        #expect(result.configuration == expected)
        #expect(result.errors.isEmpty)
    }

    @Test("Corrupt file loads defaults, keeps a .bak copy and reports an error")
    func corruptFile() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(directory: dir)
        let config = sampleConfiguration()
        try store.save(config)
        let settingsURL = dir.appendingPathComponent(ConfigFile.settings.fileName)
        let garbage = Data("{ not json".utf8)
        try garbage.write(to: settingsURL)

        let result = store.load()

        var expected = config
        expected.settings = Settings()
        #expect(result.configuration == expected)
        #expect(result.errors.count == 1)
        let error = try #require(result.errors.first)
        #expect(error.file == .settings)
        let backupURL = dir.appendingPathComponent(ConfigFile.settings.fileName + ".bak")
        #expect(error.backupURL == backupURL)
        #expect(try Data(contentsOf: backupURL) == garbage)
        // The corrupt original is moved aside so the next save starts clean.
        #expect(!FileManager.default.fileExists(atPath: settingsURL.path))
    }

    @Test("Corrupt file replaces an older .bak")
    func corruptReplacesOldBackup() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let contextsURL = dir.appendingPathComponent(ConfigFile.contexts.fileName)
        let backupURL = dir.appendingPathComponent(ConfigFile.contexts.fileName + ".bak")
        try Data("old backup".utf8).write(to: backupURL)
        try Data("[{\"broken\":".utf8).write(to: contextsURL)

        let result = ConfigStore(directory: dir).load()

        #expect(result.configuration.contexts.isEmpty)
        #expect(result.errors.map(\.file) == [.contexts])
        #expect(try Data(contentsOf: backupURL) == Data("[{\"broken\":".utf8))
    }

    @Test("Wrong JSON shape is treated as corrupt")
    func wrongShape() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"a":1}"#.utf8).write(to: dir.appendingPathComponent(ConfigFile.actions.fileName))

        let result = ConfigStore(directory: dir).load()

        #expect(result.configuration.actions.isEmpty)
        #expect(result.errors.map(\.file) == [.actions])
    }

    @Test("A failed save leaves every file of the previous save untouched")
    func failedSaveKeepsPreviousGeneration() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(directory: dir)
        let previous = sampleConfiguration()
        try store.save(previous)

        // JSON cannot represent NaN, so the settings file cannot be written.
        var broken = Configuration(contexts: [ContextItem(name: "New")], rules: [], actions: [])
        broken.settings.updateInterval = .nan
        #expect(throws: (any Error).self) { try store.save(broken) }

        let result = store.load()
        #expect(result.configuration == previous)
        #expect(result.errors.isEmpty)
        // No temporary files are left behind.
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(Set(names) == Set(ConfigFile.allCases.map(\.fileName)))
    }

    @Test("File names match the storage layout")
    func fileNames() {
        #expect(ConfigFile.allCases.map(\.fileName) == ["contexts.json", "rules.json", "actions.json", "settings.json"])
        #expect(ConfigStore.defaultDirectory.path.hasSuffix("Library/Application Support/ControlApp"))
    }
}
