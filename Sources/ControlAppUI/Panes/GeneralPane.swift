import SwiftUI
import ControlAppKit

/// Switching behaviour, default context and app preferences.
public struct GeneralPane: View {
    @Bindable private var model: GeneralSettingsModel

    public init(model: GeneralSettingsModel) {
        self.model = model
    }

    public var body: some View {
        PaneContainer(.general) {
            GeneralPaneContent(model: model)
        }
        .onAppear { model.refreshLoginItemStatus() }
    }
}

/// The pane's cards without header or scrolling; rendered on its own by the snapshot tool.
public struct GeneralPaneContent: View {
    @Bindable private var model: GeneralSettingsModel
    /// Values while the slider is dragged or the stepper is held; saved once when the gesture ends
    /// instead of rewriting the configuration at every step.
    @State private var thresholdDraft: Double?
    @State private var intervalDraft: TimeInterval?
    @State private var isEditingThreshold = false
    @State private var isEditingInterval = false

    public init(model: GeneralSettingsModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            switchingCard
            defaultContextCard
            applicationCard
        }
    }

    // MARK: Cards

    private var switchingCard: some View {
        CZCard("Context switching") {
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
        CZCard("Default context") {
            SettingsRows {
                Toggle(isOn: $model.useDefaultContext) {
                    SettingLabel("Use a default context",
                                 caption: "Activate it whenever no context reaches the confidence threshold.")
                }
                HStack(spacing: CZSpacing.s.value) {
                    SettingLabel("Default context", caption: nil)
                    Spacer(minLength: CZSpacing.s.value)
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
        CZCard("Application") {
            SettingsRows {
                VStack(alignment: .leading, spacing: CZSpacing.s.value) {
                    Toggle(isOn: $model.startAtLogin) {
                        SettingLabel("Start at login", caption: "Open ControlApp in the menu bar when you log in.")
                    }
                    if let error = model.loginItemError {
                        CZAlertBanner(title: "Could not change the login item", message: error)
                    }
                }
                Toggle(isOn: $model.notificationsEnabled) {
                    SettingLabel("Notifications", caption: "Show a notification when the active context changes.")
                }
                HStack(spacing: CZSpacing.s.value) {
                    SettingLabel("Menu bar shows", caption: nil)
                    Spacer(minLength: CZSpacing.s.value)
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

    // MARK: Rows

    private var thresholdRow: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
            HStack {
                SettingLabel("Confidence threshold",
                             caption: "A context becomes active once its confidence reaches this value.")
                Spacer(minLength: CZSpacing.s.value)
                Text(thresholdDraft ?? model.minimumConfidence, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(CZColorToken.blue))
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
            .foregroundStyle(Color.czSecondaryText)
            .tint(Color(CZColorToken.blue))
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
            get: { intervalDraft ?? model.updateInterval },
            set: { newValue in
                if isEditingInterval {
                    intervalDraft = newValue
                } else {
                    model.updateInterval = newValue
                }
            }
        )
    }

    private var intervalRow: some View {
        HStack(spacing: CZSpacing.s.value) {
            SettingLabel("Check every",
                         caption: "Seconds between periodic evaluations (1–300). Wake and network changes check at once.")
            Spacer(minLength: CZSpacing.s.value)
            HStack(spacing: CZSpacing.xs.value) {
                TextField("Seconds", value: steppedInterval, format: .number.precision(.fractionLength(0)))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: CZInputSpec.fontSize).monospacedDigit())
                    .foregroundStyle(Color.czText)
                    .frame(width: 44)
                    .czInputChrome(focused: false)
                Text("s")
                    .foregroundStyle(Color.czSecondaryText)
                Stepper("Seconds", value: steppedInterval, in: GeneralSettingsModel.intervalRange, step: 1) { editing in
                    isEditingInterval = editing
                    if !editing, let draft = intervalDraft {
                        model.updateInterval = draft
                        intervalDraft = nil
                    }
                }
                .labelsHidden()
            }
        }
    }
}

/// Stacks setting rows with a separator between each pair; toggles render as CloudZone switches.
/// Shared with the Advanced pane.
struct SettingsRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.element.id) { index, subview in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.czBorder)
                            .frame(height: 1)
                    }
                    subview
                        .padding(.top, index > 0 ? CZSpacing.s.value : CZSpacing.xs.value)
                        .padding(.bottom, index < subviews.count - 1 ? CZSpacing.s.value : 0)
                }
            }
        }
        .toggleStyle(.czSwitch)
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
                .foregroundStyle(Color.czText)
            if let caption {
                Text(caption)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.czSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
