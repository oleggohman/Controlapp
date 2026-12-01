import Foundation

/// The version labels of the running app (the compact one sits at the bottom of the icon rail).
public enum AppVersion {
    /// Label for the running app: the main bundle's version when it is an `.app` bundle,
    /// "Development build" otherwise (e.g. `swift run`).
    public static var current: String { displayText(bundle: .main) }

    /// "Version X.Y.Z (build)" from an `.app` bundle's info dictionary; any other bundle
    /// (a bare executable's directory) is treated as unbundled.
    public static func displayText(bundle: Bundle) -> String {
        displayText(info: bundle.bundleURL.pathExtension == "app" ? bundle.infoDictionary : nil)
    }

    /// "Version X.Y.Z (build)"; "Version X.Y.Z" without a build number;
    /// "Development build" without a marketing version.
    public static func displayText(info: [String: Any]?) -> String {
        guard let short = trimmed(info?["CFBundleShortVersionString"]) else { return "Development build" }
        guard let build = trimmed(info?["CFBundleVersion"]) else { return "Version \(short)" }
        return "Version \(short) (\(build))"
    }

    /// Two-line label for the 76 pt icon rail of the running app.
    public static var currentCompact: String { compactText(bundle: .main) }

    /// `compactText(info:)` for an `.app` bundle; any other bundle is treated as unbundled.
    public static func compactText(bundle: Bundle) -> String {
        compactText(info: bundle.bundleURL.pathExtension == "app" ? bundle.infoDictionary : nil)
    }

    /// "vX.Y.Z" over "(build)"; "vX.Y.Z" without a build number; "Dev" without a marketing version.
    public static func compactText(info: [String: Any]?) -> String {
        guard let short = trimmed(info?["CFBundleShortVersionString"]) else { return "Dev" }
        guard let build = trimmed(info?["CFBundleVersion"]) else { return "v\(short)" }
        return "v\(short)\n(\(build))"
    }

    /// The value as a non-empty, whitespace-trimmed string, or nil.
    private static func trimmed(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }
}
