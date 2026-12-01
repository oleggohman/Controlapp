import AppKit
import SwiftUI
import ControlAppKit
import ControlAppUI

// Renders SwiftUI scenes to PNG headlessly: an offscreen NSHostingView inside a borderless
// NSWindow, captured with cacheDisplay(in:to:) (ImageRenderer cannot draw AppKit-backed controls).
//
// Usage: SnapshotTool [scene ...] [--appearance light|dark|both] [--out DIR]
// Without scene names every registered scene is rendered. Output: DIR/<scene>-<appearance>.png.
//        SnapshotTool --app-icon DIR
// Writes the ten exact-pixel app icon PNGs (icon_16x16.png … icon_512x512@2x.png) into DIR,
// ready for `iconutil -c icns` (see scripts/make-icon.sh).

/// Registered scenes. Later tasks add panes here.
enum SceneRegistry {
    /// Rail version label of the main-window scenes: `SNAPSHOT_VERSION_TEXT` when set (the README script passes
    /// the release version), else the fixture's.
    @MainActor static var versionText: String {
        let override = ProcessInfo.processInfo.environment["SNAPSHOT_VERSION_TEXT"] ?? ""
        return override.isEmpty ? PreviewFixtures.versionText : override
    }

    @MainActor static let all: [(name: String, view: () -> AnyView)] = [
        ("gallery", { AnyView(CAComponentGallery()) }),
        ("main-window", {
            AnyView(
                MainWindow(
                    coordinator: PreviewFixtures.makeCoordinator(),
                    loginItems: PreviewFixtures.makeLoginItemService(),
                    updates: PreviewFixtures.makeUpdatesModel(),
                    versionText: SceneRegistry.versionText
                )
                .frame(width: 1040, height: 760)
            )
        }),
        ("main-window-rules", {
            AnyView(
                MainWindow(
                    coordinator: PreviewFixtures.makeCoordinator(),
                    loginItems: PreviewFixtures.makeLoginItemService(),
                    updates: PreviewFixtures.makeUpdatesModel(),
                    selection: .rules,
                    versionText: SceneRegistry.versionText
                )
                .frame(width: 1040, height: 1000)  // tall enough for every fixture card (README image)
            )
        }),
        ("main-window-actions", {
            AnyView(
                MainWindow(
                    coordinator: PreviewFixtures.makeCoordinator(),
                    loginItems: PreviewFixtures.makeLoginItemService(),
                    updates: PreviewFixtures.makeUpdatesModel(),
                    selection: .actions,
                    versionText: SceneRegistry.versionText
                )
                .frame(width: 1040, height: 900)
            )
        }),
        ("main-window-switching-off", {
            // Automatic switching off: the pane header shows the "Switching is off" chip.
            let coordinator = PreviewFixtures.makeCoordinator()
            coordinator.setSwitchingEnabled(false)
            return AnyView(
                MainWindow(
                    coordinator: coordinator,
                    loginItems: PreviewFixtures.makeLoginItemService(),
                    updates: PreviewFixtures.makeUpdatesModel(),
                    selection: .rules,
                    versionText: SceneRegistry.versionText
                )
                .frame(width: 1040, height: 760)
            )
        }),
        ("general", {
            let model = GeneralSettingsModel(
                coordinator: PreviewFixtures.makeCoordinator(),
                loginItems: PreviewFixtures.makeLoginItemService(enabled: true)
            )
            model.useDefaultContext = true
            model.startAtLogin = true
            return AnyView(
                GeneralPaneContent(model: model, updates: PreviewFixtures.makeUpdatesModel())
                    .padding(CASpacing.xl.value)
                    .frame(width: 760)
                    .background(Color.ca(.windowBackground))
            )
        }),
        ("general-check-enabled", {
            // The shipped app's state: a real updater that can check, so "Check Now" is enabled.
            let model = GeneralSettingsModel(
                coordinator: PreviewFixtures.makeCoordinator(),
                loginItems: PreviewFixtures.makeLoginItemService(enabled: true)
            )
            model.useDefaultContext = true
            model.startAtLogin = true
            return AnyView(
                GeneralPaneContent(model: model, updates: PreviewFixtures.makeUpdatesModel(canCheck: true))
                    .padding(CASpacing.xl.value)
                    .frame(width: 760)
                    .background(Color.ca(.windowBackground))
            )
        }),
        ("contexts", {
            let model = ContextOutlineModel(coordinator: PreviewFixtures.makeCoordinator())
            model.selectedID = PreviewFixtures.homeID
            return AnyView(
                ContextsPaneContent(model: model)
                    .padding(CASpacing.xl.value)
                    .frame(width: 760)
                    .background(Color.ca(.windowBackground))
            )
        }),
        ("context-editor", {
            let model = ContextOutlineModel(coordinator: PreviewFixtures.makeCoordinator())
            let draft = model.draft(for: PreviewFixtures.officeID) ?? model.newDraft(parentID: nil)
            return AnyView(ContextEditor(model: model, draft: draft) {})
        }),
        ("rules", {
            let coordinator = PreviewFixtures.makeCoordinator()
            let model = RuleEditorModel(coordinator: coordinator)
            model.selectedID = model.rows.first(where: { $0.contextName == "Work" })?.id
            return AnyView(
                RulesPaneContent(model: model, outline: ContextOutlineModel(coordinator: coordinator), onShowContexts: {})
                    .padding(CASpacing.xl.value)
                    .frame(width: 860)
                    .background(Color.ca(.windowBackground))
            )
        }),
        ("rule-editor", {
            let model = RuleEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let ruleID = model.coordinator.rules.first(where: { $0.type == .ipAddress })?.id
            let draft = ruleID.flatMap { model.draft(for: $0) } ?? model.newDraft(contextID: nil)
            return AnyView(RuleEditor(model: model, draft: draft) {})
        }),
        ("rule-editor-wifi", {
            // Two networks: one row each, the generated summary below the description.
            let model = RuleEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let ruleID = model.coordinator.rules.first(where: { $0.type == .wifiSSID })?.id
            let draft = ruleID.flatMap { model.draft(for: $0) } ?? model.newDraft(contextID: nil)
            return AnyView(RuleEditor(model: model, draft: draft) {})
        }),
        ("rule-editor-wifi-many", {
            // Eight networks: the middle of the sheet scrolls so the buttons stay on screen.
            let model = RuleEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let rows = (1...8).map { ["ssid": "Office-\($0)"] }
            let draft = RuleDraft(type: .wifiSSID, rows: rows, contextID: PreviewFixtures.officeID)
            return AnyView(RuleEditor(model: model, draft: draft) {})
        }),
        ("rule-editor-time", {
            // Two ranges; the second has an invalid end so its row shows a message.
            let model = RuleEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let draft = RuleDraft(type: .timeOfDay,
                                  rows: [["day": "weekday", "start": "09:00", "end": "12:00"],
                                         ["day": "weekday", "start": "13:00", "end": "25:00"]],
                                  contextID: PreviewFixtures.workID)
            return AnyView(RuleEditor(model: model, draft: draft) {})
        }),
        ("rule-editor-microphone", {
            // App rows (icon + name), a just-added blank row and "Add all video-call apps".
            let model = RuleEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let ruleID = model.coordinator.rules.first(where: { $0.type == .microphoneInUse })?.id
            var draft = ruleID.flatMap { model.draft(for: $0) } ?? model.newDraft(contextID: nil)
            draft.addRow()
            return AnyView(RuleEditor(model: model, draft: draft) {})
        }),
        ("rule-editor-microphone-two", {
            // A new microphone rule with two picked apps: no blank row, "Add application" opens the picker.
            let model = RuleEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let draft = RuleDraft(type: .microphoneInUse,
                                  rows: [["bundleID": "us.zoom.xos", "name": "zoom.us"],
                                         ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"]],
                                  contextID: PreviewFixtures.workID)
            return AnyView(RuleEditor(model: model, draft: draft) {})
        }),
        ("application-picker", {
            // Query "s" with Slack already in the list: ranked results, folders, highlight, "Added" mark.
            let model = ApplicationPickerModel(catalog: PreviewFixtures.makeIndexedApplicationCatalog(),
                                               existing: [["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"]])
            model.query = "s"
            return AnyView(ApplicationPicker(model: model, onPick: { _ in }, onCancel: {}))
        }),
        ("application-picker-empty", {
            // No match for the query: the empty-state text.
            let model = ApplicationPickerModel(catalog: PreviewFixtures.makeIndexedApplicationCatalog())
            model.query = "Xcode"
            return AnyView(ApplicationPicker(model: model, onPick: { _ in }, onCancel: {}))
        }),
        ("actions", {
            let model = ActionEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            model.selectedID = model.rows.first?.id
            model.testResult = .success("“Open Slack” ran successfully.")
            return AnyView(
                ActionsPaneContent(model: model)
                    .padding(CASpacing.xl.value)
                    .frame(width: 860)
                    .background(Color.ca(.windowBackground))
            )
        }),
        ("action-editor", {
            // Open Application with two apps (icon + name rows) and a failed test run.
            let model = ActionEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let actionID = model.coordinator.actions.first(where: { $0.type == .openApplication })?.id
            var draft = actionID.flatMap { model.draft(for: $0) } ?? model.newDraft(contextID: nil)
            draft.rows = Array(draft.rows.prefix(2))
            draft.delay = 5
            return AnyView(ActionEditor(model: model, draft: draft,
                                        testResult: .failure("Could not open Safari")) {})
        }),
        ("action-editor-new", {
            // A new Open Application action: one blank row with "Choose application…".
            let model = ActionEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            return AnyView(ActionEditor(model: model, draft: model.newDraft(contextID: PreviewFixtures.workID)) {})
        }),
        ("action-editor-script", {
            let model = ActionEditorModel(coordinator: PreviewFixtures.makeCoordinator())
            let actionID = model.coordinator.actions.first(where: { $0.type == .shellScript })?.id
            let draft = actionID.flatMap { model.draft(for: $0) } ?? model.newDraft(contextID: nil)
            return AnyView(ActionEditor(model: model, draft: draft) {})
        }),
        ("sources", {
            let model = EvidenceSourcesModel(coordinator: PreviewFixtures.makeCoordinator())
            return AnyView(
                EvidenceSourcesPaneContent(model: model)
                    .padding(CASpacing.xl.value)
                    .frame(width: 860)
                    .background(Color.ca(.windowBackground))
            )
        }),
        ("advanced", {
            let model = AdvancedSettingsModel(coordinator: PreviewFixtures.makeCoordinator())
            return AnyView(
                AdvancedPaneContent(model: model)
                    .padding(CASpacing.xl.value)
                    .frame(width: 860)
                    .background(Color.ca(.windowBackground))
            )
        }),
        ("app-icon", { AnyView(AppIconView(edge: 256)) }),
        ("menu-bar", {
            let model = MenuBarModel(
                coordinator: PreviewFixtures.makeCoordinator(), updates: PreviewFixtures.makeUpdatesModel())
            model.stickForcedContexts = true
            return AnyView(MenuBarPanel(model: model).padding(CASpacing.s.value).background(Color.ca(.windowBackground)))
        }),
    ]
}

enum SnapshotAppearance: String, CaseIterable {
    case light, dark

    var nsAppearance: NSAppearance? {
        NSAppearance(named: self == .light ? .aqua : .darkAqua)
    }
}

struct Options {
    var sceneNames: [String] = []
    var appearances: [SnapshotAppearance] = SnapshotAppearance.allCases
    var outputDirectory = URL(fileURLWithPath: "build/snapshots", isDirectory: true)
    /// Set by `--app-icon DIR`: render the iconset instead of scenes.
    var appIconDirectory: URL?
}

func usage() -> String {
    "usage: SnapshotTool [scene ...] [--appearance light|dark|both] [--out DIR]\n"
        + "       SnapshotTool --app-icon DIR\nscenes: "
        + MainActor.assumeIsolated { SceneRegistry.all.map(\.name).joined(separator: ", ") }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    MainActor.assumeIsolated { PreviewFixtures.removeTemporaryFiles() }
    exit(2)
}

func parseOptions(_ arguments: [String]) -> Options {
    var options = Options()
    var iterator = arguments.makeIterator()
    while let argument = iterator.next() {
        switch argument {
        case "--appearance":
            guard let value = iterator.next() else { fail(usage()) }
            if value == "both" {
                options.appearances = SnapshotAppearance.allCases
            } else if let appearance = SnapshotAppearance(rawValue: value) {
                options.appearances = [appearance]
            } else {
                fail("unknown appearance '\(value)'\n" + usage())
            }
        case "--out":
            guard let value = iterator.next() else { fail(usage()) }
            options.outputDirectory = URL(fileURLWithPath: value, isDirectory: true)
        case "--app-icon":
            guard let value = iterator.next() else { fail(usage()) }
            options.appIconDirectory = URL(fileURLWithPath: value, isDirectory: true)
        case "-h", "--help":
            print(usage())
            exit(0)
        default:
            if argument.hasPrefix("-") { fail("unknown option '\(argument)'\n" + usage()) }
            options.sceneNames.append(argument)
        }
    }
    return options
}

@MainActor
func renderPNG(_ view: AnyView, appearance: SnapshotAppearance) -> Data? {
    let hostingView = NSHostingView(rootView: view)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
        styleMask: .borderless,
        backing: .buffered,
        defer: false
    )
    window.appearance = appearance.nsAppearance
    window.contentView = hostingView

    // Size the window to the view's ideal size, then let SwiftUI lay out and draw.
    let size = hostingView.fittingSize
    guard size.width > 0, size.height > 0 else { return nil }
    window.setContentSize(size)
    hostingView.frame = NSRect(origin: .zero, size: size)
    hostingView.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    hostingView.layoutSubtreeIfNeeded()

    guard let bitmap = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else { return nil }
    hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
    window.close()
    return bitmap.representation(using: .png, properties: [:])
}

/// Iconset file names with their pixel edge lengths (the names `iconutil` requires).
let appIconSlots: [(name: String, edge: Int)] = [16, 32, 128, 256, 512].flatMap { size in
    [("icon_\(size)x\(size).png", size), ("icon_\(size)x\(size)@2x.png", size * 2)]
}

/// Renders the app icon at exactly `edge` × `edge` pixels (scale 1, independent of any
/// display's backing scale) and returns PNG data, or nil if the pixel size comes out wrong.
@MainActor
func renderAppIconPNG(edge: Int) -> Data? {
    let renderer = ImageRenderer(content: AppIconView(edge: CGFloat(edge)))
    renderer.scale = 1
    renderer.isOpaque = false
    guard let image = renderer.cgImage, image.width == edge, image.height == edge else { return nil }
    let bitmap = NSBitmapImageRep(cgImage: image)
    guard bitmap.pixelsWide == edge, bitmap.pixelsHigh == edge else { return nil }
    return bitmap.representation(using: .png, properties: [:])
}

@MainActor
func writeAppIcon(to directory: URL) {
    do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
        fail("cannot create \(directory.path): \(error)")
    }
    for slot in appIconSlots {
        guard let png = renderAppIconPNG(edge: slot.edge) else {
            fail("failed to render \(slot.name) at \(slot.edge)x\(slot.edge) px")
        }
        let url = directory.appendingPathComponent(slot.name)
        do {
            try png.write(to: url, options: .atomic)
        } catch {
            fail("cannot write \(url.path): \(error)")
        }
        print("\(url.path) (\(slot.edge)x\(slot.edge) px)")
    }
}

MainActor.assumeIsolated {
    let options = parseOptions(Array(CommandLine.arguments.dropFirst()))
    if let iconDirectory = options.appIconDirectory {
        guard options.sceneNames.isEmpty else { fail("--app-icon takes no scene names\n" + usage()) }
        NSApplication.shared.setActivationPolicy(.prohibited)
        writeAppIcon(to: iconDirectory)
        PreviewFixtures.removeTemporaryFiles()
        return
    }
    var selected = SceneRegistry.all
    if !options.sceneNames.isEmpty {
        selected = options.sceneNames.map { name in
            guard let scene = SceneRegistry.all.first(where: { $0.name == name }) else {
                fail("unknown scene '\(name)'\n" + usage())
            }
            return scene
        }
    }

    // No Dock icon or menu bar; drawing still works without activating the app.
    NSApplication.shared.setActivationPolicy(.prohibited)

    do {
        try FileManager.default.createDirectory(at: options.outputDirectory, withIntermediateDirectories: true)
    } catch {
        fail("cannot create \(options.outputDirectory.path): \(error)")
    }

    for scene in selected {
        for appearance in options.appearances {
            guard let png = renderPNG(scene.view(), appearance: appearance) else {
                fail("failed to render \(scene.name) (\(appearance.rawValue))")
            }
            let url = options.outputDirectory.appendingPathComponent("\(scene.name)-\(appearance.rawValue).png")
            do {
                try png.write(to: url, options: .atomic)
            } catch {
                fail("cannot write \(url.path): \(error)")
            }
            print("\(url.path) (\(png.count) bytes)")
        }
    }
    PreviewFixtures.removeTemporaryFiles()
}
