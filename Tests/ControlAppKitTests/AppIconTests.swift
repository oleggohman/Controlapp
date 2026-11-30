import Foundation
import Testing

@Suite("App icon (Resources/AppIcon.icns)")
struct AppIconTests {
    static let icnsURL = InfoPlistTests.repoRoot.appendingPathComponent("Resources/AppIcon.icns")

    /// Every iconset slot macOS expects, with its pixel edge length.
    static let expectedSlots: [String: Int] = [
        "icon_16x16.png": 16, "icon_16x16@2x.png": 32,
        "icon_32x32.png": 32, "icon_32x32@2x.png": 64,
        "icon_128x128.png": 128, "icon_128x128@2x.png": 256,
        "icon_256x256.png": 256, "icon_256x256@2x.png": 512,
        "icon_512x512.png": 512, "icon_512x512@2x.png": 1024,
    ]

    @Test("AppIcon.icns exists")
    func exists() {
        #expect(FileManager.default.fileExists(atPath: Self.icnsURL.path))
    }

    @Test("AppIcon.icns unpacks into all ten iconset sizes with exact pixel dimensions")
    func containsAllSizes() throws {
        try #require(FileManager.default.fileExists(atPath: Self.icnsURL.path))
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppIconTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: workDir) }
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        let iconset = workDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        process.arguments = ["-c", "iconset", Self.icnsURL.path, "-o", iconset.path]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)

        let names = Set(try FileManager.default.contentsOfDirectory(atPath: iconset.path))
        #expect(names == Set(Self.expectedSlots.keys))
        for (name, edge) in Self.expectedSlots where names.contains(name) {
            let size = try Self.pixelSize(ofPNG: iconset.appendingPathComponent(name))
            #expect(size.width == edge && size.height == edge, "\(name) is \(size.width)x\(size.height), expected \(edge)")
        }
    }

    /// Reads width/height from the PNG IHDR chunk (big-endian at byte offsets 16 and 20).
    static func pixelSize(ofPNG url: URL) throws -> (width: Int, height: Int) {
        let data = try Data(contentsOf: url)
        try #require(data.count >= 24 && data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        func uint32(at offset: Int) -> Int {
            data[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        return (uint32(at: 16), uint32(at: 20))
    }
}
