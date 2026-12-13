import Foundation
import Testing
@testable import ControlAppKit

@Suite("RuleDisplayText")
@MainActor
struct RuleDisplayTextTests {
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)

    /// Display text over the given contexts with an application catalog knowing the given apps.
    private func display(
        apps: [(String, String)] = [], contexts: [ContextItem]? = nil
    ) async -> RuleDisplayText {
        let installed = apps.map {
            InstalledApplication(bundleID: $0.0, name: $0.1,
                                 url: URL(fileURLWithPath: "/Applications/\($0.1).app"))
        }
        let catalog = ApplicationCatalog(enumerator: FixedApplicationEnumerator(installed),
                                        lookup: FixedApplicationLookup())
        await catalog.refresh()
        return RuleDisplayText(applications: catalog, tree: ContextTree(contexts: contexts ?? [home, work]))
    }

    @Test("the description the user wrote wins over the generated summary")
    func userDescriptionWins() async {
        let text = await display()
        let described = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id,
                             description: "Living room")
        let blank = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id)
        let generated = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"], ["ssid": "Guest"]],
                             contextID: home.id, description: "Wi-Fi: HomeNet, Guest")
        #expect(text.storedDescription(of: described) == "Living room")
        #expect(text.storedDescription(of: blank) == nil)
        // Non-app generated summaries are kept as the stored description (the editor decides whether it is
        // the user's text by comparing it with the current summary); only 1.0.0 app summaries are dropped.
        // Non-app generated summaries stay stored; the editor compares them with the current summary to
        // decide whether they are the user's text. Only 1.0.0 app summaries are dropped here.
        #expect(text.storedDescription(of: generated) == "Wi-Fi: HomeNet, Guest")
        #expect(text.summary(type: .wifiSSID, objects: described.objects) == "Wi-Fi network is HomeNet")
    }

    @Test("app rules name their apps, never bundle IDs")
    func appRulesNameApps() async {
        let text = await display(apps: [("us.zoom.xos", "Zoom"), ("com.apple.Safari", "Safari")])
        let zoom = ["bundleID": "us.zoom.xos"]
        let safari = ["bundleID": "com.apple.Safari"]
        #expect(text.rowSummary(type: .runningApplication, object: zoom) == "Zoom")
        #expect(text.summary(type: .runningApplication, objects: [zoom]) == "Zoom is running")
        #expect(text.summary(type: .activeApplication, objects: [safari]) == "Safari is the active application")
        #expect(text.summary(type: .microphoneInUse, objects: [zoom, safari]) == "Zoom, Safari")
        #expect(text.sentence(type: .microphoneInUse, object: zoom) == "Microphone in use by Zoom")
        let shown = [
            text.summary(type: .runningApplication, objects: [zoom]),
            text.summary(type: .activeApplication, objects: [safari]),
            text.summary(type: .microphoneInUse, objects: [zoom, safari]),
            text.rowSummary(type: .microphoneInUse, object: safari),
            text.sentence(type: .runningApplication, object: zoom),
        ]
        BundleIDVisibility.assertNone(in: shown, fixtures: ["us.zoom.xos", "com.apple.Safari"])
    }

    @Test("1.0.0-style descriptions do not leak bundle IDs")
    func legacyDescriptionsDoNotLeakBundleIDs() async {
        let text = await display(apps: [("us.zoom.xos", "zoom.us"), ("com.apple.FaceTime", "FaceTime")])
        let rules = [
            Rule(type: .runningApplication, objects: [["bundleID": "us.zoom.xos"]], contextID: home.id,
                 description: "us.zoom.xos is running"),
            // The app and type changed after the summary was generated.
            Rule(type: .activeApplication, objects: [["bundleID": "com.apple.FaceTime"]], contextID: home.id,
                 description: "com.apple.mail is running"),
            Rule(type: .microphoneInUse,
                 objects: [["bundleID": "us.zoom.xos"], ["bundleID": "com.apple.FaceTime"]],
                 contextID: home.id,
                 description: "Microphone in use by us.zoom.xos, com.apple.FaceTime"),
        ]
        #expect(rules.allSatisfy { text.storedDescription(of: $0) == nil })
        let shown = rules.map { text.storedDescription(of: $0) ?? text.summary(type: $0.type, objects: $0.objects) }
        #expect(shown == [
            "zoom.us is running",
            "FaceTime is the active application",
            "zoom.us, FaceTime",
        ])
        BundleIDVisibility.assertNone(
            in: shown, fixtures: ["us.zoom.xos", "com.apple.FaceTime", "com.apple.mail"])
    }

    @Test("contextActive rows resolve the context name through the tree")
    func contextActiveResolvesContextName() async {
        let focus = ContextItem(name: "Deep Work", iconColor: .pink)
        let text = await display(contexts: [home, work, focus])
        let object = ["context": focus.id.uuidString]
        #expect(text.rowSummary(type: .contextActive, object: object) == "Deep Work")
        #expect(text.sentence(type: .contextActive, object: object) == "Context Deep Work is active")
        #expect(text.summary(type: .contextActive,
                             objects: [object, ["context": home.id.uuidString]])
                == "Active contexts: Deep Work, Home")
        #expect(text.rowSummary(type: .contextActive, object: ["context": UUID().uuidString]) == "?")
        #expect(text.rowSummary(type: .contextActive, object: ["context": "not-a-uuid"]) == "?")
    }
}
