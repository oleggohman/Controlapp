import SwiftUI
import ControlAppKit

/// Switching behaviour, default context, app preferences and software updates.
public struct GeneralPane: View {
    @Bindable private var model: GeneralSettingsModel
    private let updates: UpdatesSettingsModel

    public init(model: GeneralSettingsModel, updates: UpdatesSettingsModel) {
        self.model = model
        self.updates = updates
    }

    public var body: some View {
        PaneContainer(.general) {
            GeneralPaneContent(model: model, updates: updates)
        }
        .onAppear {
            model.refreshLoginItemStatus()
            updates.refresh()
        }
        .onDisappear { model.commitStagedUpdateInterval() }
    }
}

/// The pane's cards without header or scrolling; rendered on its own by the snapshot tool.
public struct GeneralPaneContent: View {
    @Bindable private var model: GeneralSettingsModel
    @Bindable private var updates: UpdatesSettingsModel
    /// Value while the slider is dragged; saved once when the drag ends instead of rewriting the
    /// configuration at every step. (The interval has no such state: macOS reports no begin or end for
    /// a held stepper, so the model debounces it, see `stageUpdateInterval`.)
    @State private var thresholdDraft: Double?
    @State private var isEditingThreshold = false

    public init(model: GeneralSettingsModel, updates: UpdatesSettingsModel) {
        self.model = model
        self.updates = updates
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            switchingCard
            defaultContextCard
            applicationCard
            updatesCard
        }
    }

    // MARK: Cards

    private var switchingCard: some View {
        CACard("Context switching") {
            SettingsRows {
                Toggle(isOn: $model.enableSwitching) {
                    SettingLabel("Switch contexts automatically",
                                 caption: "Evaluate rules periodically and activate the best matching context.")
                }
                Toggle(isOn: $model.switchSmoothing) {
                    SettingLabel("Smooth switching",
                                 caption: "Only switch after the same result in two evaluations in a row.")
                }
                .disabled(!model.enableSwitching)
                thresholdRow
                intervalRow
            }
        }
    }

    private var defaultContextCard: some View {
        CACard("Default context") {
            SettingsRows {
                Toggle(isOn: $model.useDefaultContext) {
                    SettingLabel("Use a default context",
                                 caption: "Activate it whenever no context reaches the confidence threshold.")
                }
                HStack(spacing: CASpacing.s.value) {
                    SettingLabel("Default context", caption: nil)
                    Spacer(minLength: CASpacing.s.value)
                    Picker("Default context", selection: $model.defaultContextID) {
                        if model.defaultContextID == nil {
                            Text("None").tag(UUID?.none)
                        }
                        ForEach(model.defaultContextOptions) { option in
                            Text(option.title).tag(Optional(option.id))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 220)
                }
                .disabled(!model.useDefaultContext || model.defaultContextOptions.isEmpty)
                Toggle(isOn: $model.restorePersistentContext) {
                    SettingLabel("Restore contexts at launch",
                                 caption: "Reactivate the contexts that were active at quit, without arrival actions.")
                }
            }
        }
    }

    private var applicationCard: some View {
        CACard("Application") {
            SettingsRows {
                VStack(alignment: .leading, spacing: CASpacing.s.value) {
                    Toggle(isOn: $model.startAtLogin) {
                        SettingLabel("Start at login", caption: "Open ControlApp in the menu bar when you log in.")
                    }
                    if let error = model.loginItemError {
                        CAAlertBanner(title: "Could not change the login item", message: error)
                    }
                }
                Toggle(isOn: $model.notificationsEnabled) {
                    SettingLabel("Notifications", caption: "Show a notification when the active context changes or an update is available.")
                }
                HStack(spacing: CASpacing.s.value) {
                    SettingLabel("Menu bar shows", caption: nil)
                    Spacer(minLength: CASpacing.s.value)
                    Picker("Menu bar shows", selection: $model.menuBarDisplay) {
                        ForEach(MenuBarDisplay.allCases, id: \.self) { display in
                            Text(GeneralSettingsModel.title(for: display)).tag(display)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }
        }
    }

    private var updatesCard: some View {
        CACard("Updates") {
            SettingsRows {
                Toggle(isOn: $updates.automaticallyChecksForUpdates) {
                    SettingLabel("Check for updates automatically",
                                 caption: "Look for a new version once a day and ask before installing it.")
                }
                Toggle(isOn: $updates.automaticallyDownloadsUpdates) {
                    SettingLabel("Install updates automatically",
                                 caption: "Download and install new versions without asking.")
                }
                .disabled(!updates.canChangeAutomaticDownloads)
                HStack(spacing: CASpacing.s.value) {
                    SettingLabel("Software update", caption: updates.lastCheckText)
                    Spacer(minLength: CASpacing.s.value)
                    Button {
                        updates.checkForUpdates()
                    } label: {
                        Label("Check Now", systemImage: "arrow.triangle.2.circlepath")
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(.ca(.secondary, size: .small))
                    .disabled(!updates.canCheckForUpdates)
                }
            }
        }
    }

    // MARK: Rows

    private var thresholdRow: some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            HStack {
                SettingLabel("Confidence threshold",
                             caption: "A context becomes active once its confidence reaches this value.")
                Spacer(minLength: CASpacing.s.value)
                Text(thresholdDraft ?? model.minimumConfidence, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(CAColorToken.blue))
            }
            // No `step`: on macOS it draws a tick mark per step. Round to whole percents instead.
            Slider(value: roundedThreshold, in: GeneralSettingsModel.thresholdRange) {
                Text("Confidence threshold")
            } minimumValueLabel: {
                Text("50%")
            } maximumValueLabel: {
                Text("100%")
            } onEditingChanged: { editing in
                isEditingThreshold = editing
                if !editing, let draft = thresholdDraft {
                    model.minimumConfidence = draft
                    thresholdDraft = nil
                }
            }
            .labelsHidden()
            .font(.system(size: 11))
            .foregroundStyle(Color.caSecondaryText)
            .tint(Color(CAColorToken.blue))
        }
    }

    private var roundedThreshold: Binding<Double> {
        Binding(
            get: { thresholdDraft ?? model.minimumConfidence },
            set: { newValue in
                let rounded = (newValue * 100).rounded() / 100
                // Changes outside a drag (e.g. arrow keys) are saved at once.
                if isEditingThreshold {
                    thresholdDraft = rounded
                } else {
                    model.minimumConfidence = rounded
                }
            }
        )
    }

    private var steppedInterval: Binding<TimeInterval> {
        Binding(
            get: { model.displayedUpdateInterval },
            set: { model.stageUpdateInterval($0) }
        )
    }

    private var intervalRow: some View {
        HStack(spacing: CASpacing.s.value) {
            SettingLabel("Check every",
                         caption: "Seconds between periodic evaluations (1–300). Wake and network changes check at once.")
            Spacer(minLength: CASpacing.s.value)
            HStack(spacing: CASpacing.xs.value) {
                TextField("Seconds", value: steppedInterval, format: .number.precision(.fractionLength(0)))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: CAInputSpec.fontSize).monospacedDigit())
                    .foregroundStyle(Color.caText)
                    .frame(width: 44)
                    .caInputChrome(focused: false)
                Text("s")
                    .foregroundStyle(Color.caSecondaryText)
                Stepper("Seconds", value: steppedInterval, in: GeneralSettingsModel.intervalRange, step: 1)
                    .labelsHidden()
            }
        }
    }
}

/// Stacks setting rows with a separator between each pair; toggles render as ControlApp switches.
/// Shared with the Advanced pane.
struct SettingsRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.element.id) { index, subview in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.caBorder)
                            .frame(height: 1)
                    }
                    subview
                        .padding(.top, index > 0 ? CASpacing.s.value : CASpacing.xs.value)
                        .padding(.bottom, index < subviews.count - 1 ? CASpacing.s.value : 0)
                }
            }
        }
        .toggleStyle(.caSwitch)
    }
}

/// Title with an optional caption below.
struct SettingLabel: View {
    let title: String
    let caption: String?

    init(_ title: String, caption: String?) {
        self.title = title
        self.caption = caption
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.caText)
            if let caption {
                Text(caption)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.caSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
