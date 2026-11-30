import Foundation
import ControlAppKit

// Release helper for scripts/release.sh and scripts/bump-version.sh. Pure: it never touches git or the network;
// the caller supplies the published appcast (e.g. `git show origin/gh-pages:appcast.xml`).
//
// Usage: ReleaseTool next-build --appcast <file|-> --version X.Y.Z
// Prints the next CFBundleVersion to stdout. A missing file or empty input means nothing is published yet (build 1).
// Exit codes: 0 success, 1 rejected version or malformed appcast, 2 usage error.

let usage = "usage: ReleaseTool next-build --appcast <file|-> --version X.Y.Z"

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data("ReleaseTool: \(message)\n".utf8))
    exit(code)
}

func parseOptions(_ arguments: ArraySlice<String>) -> [String: String] {
    var options: [String: String] = [:]
    var rest = arguments
    while let flag = rest.popFirst() {
        guard ["--appcast", "--version"].contains(flag), options[flag] == nil, let value = rest.popFirst() else {
            fail("unexpected argument '\(flag)'\n\(usage)", code: 2)
        }
        options[flag] = value
    }
    return options
}

func readAppcast(_ source: String) -> Data? {
    if source == "-" {
        return FileHandle.standardInput.readDataToEndOfFile()
    }
    guard FileManager.default.fileExists(atPath: source) else { return nil }
    do {
        return try Data(contentsOf: URL(fileURLWithPath: source))
    } catch {
        fail("cannot read \(source): \(error.localizedDescription)", code: 1)
    }
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.first == "next-build" else { fail(usage, code: 2) }
let options = parseOptions(arguments.dropFirst())
guard let source = options["--appcast"], let version = options["--version"] else { fail(usage, code: 2) }

do {
    let build = try ReleaseVersioning.nextBuild(appcast: readAppcast(source), requestedVersion: version)
    print(build)
} catch let error as ReleaseVersioningError {
    fail(error.description, code: 1)
} catch {
    fail("\(error)", code: 1)
}
