import Foundation

/// The version label of the running app at the bottom of the icon rail.
public enum AppVersion {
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
