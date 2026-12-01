import SwiftUI
import ControlAppKit

/// Static showcase of every ControlApp component and state; rendered by `SnapshotTool gallery`.
public struct CAComponentGallery: View {
    public init() {}

    private let variants: [(String, CAButtonVariant)] = [
        ("Primary", .primary), ("Secondary", .secondary), ("Inverted", .inverted),
        ("Inv. transparent", .invertedTransparent), ("Transparent", .transparent), ("Link", .link),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            Text("ControlApp components")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.ca(.text))

            section("Buttons — default / hover / disabled") {
                VStack(alignment: .leading, spacing: CASpacing.s.value) {
                    buttonRow(hover: false, enabled: true)
                    buttonRow(hover: true, enabled: true)
                    buttonRow(hover: false, enabled: false)
                }
                .padding(CASpacing.s.value)
                .background(
                    RoundedRectangle(cornerRadius: CARadius.m.value, style: .continuous).fill(Color.ca(.panel))
                )
            }

            section("Button sizes") {
                HStack(spacing: CASpacing.s.value) {
                    Button("Small") {}.buttonStyle(.ca(.primary, size: .small))
                    Button("Normal") {}.buttonStyle(.ca(.primary, size: .normal))
                    Button("Large") {}.buttonStyle(.ca(.primary, size: .large))
                    Button("Huge") {}.buttonStyle(.ca(.primary, size: .huge))
                }
            }

            section("Inputs — empty / filled / focused / disabled") {
                HStack(spacing: CASpacing.s.value) {
                    CATextField("Context name", text: .constant(""))
                    CATextField("Context name", text: .constant("Home"))
                    CATextField("SSID", text: .constant("Office-5G"))
                        .environment(\.caPreviewInteraction, true)
                    CATextField("Disabled", text: .constant("Read only"))
                        .disabled(true)
                }
            }

            section("Card and alerts") {
                HStack(alignment: .top, spacing: CASpacing.s.value) {
                    CACard("Card title") {
                        Text("Body text inside a ControlApp card on the panel role.")
                            .foregroundStyle(Color.ca(.secondaryText))
                    }
                    VStack(spacing: CASpacing.xs.value) {
                        CAAlertBanner(
                            title: "Location access denied",
                            message: "Wi-Fi rules cannot match until access is granted.",
                            actionTitle: "Grant access",
                            action: {}
                        )
                        CAAlertBanner(.warning, title: "Script timed out", message: "Killed after 5 s.")
                        CAAlertBanner(.success, title: "Action ran", message: "“Open Slack” ran successfully.")
                    }
                }
            }

            section("Option cards — unchecked / hover / checked / disabled") {
                HStack(spacing: CASpacing.s.value) {
                    Toggle(isOn: .constant(false)) { optionLabel("Work", "Office Wi-Fi") }
                    Toggle(isOn: .constant(false)) { optionLabel("Home", "Home Wi-Fi") }
                        .environment(\.caPreviewInteraction, true)
                    Toggle(isOn: .constant(true)) { optionLabel("Travel", "Any network") }
                    Toggle(isOn: .constant(false)) { optionLabel("Disabled", "Not available") }
                        .disabled(true)
                }
                .toggleStyle(.caOptionCard)
            }

            section("Switches") {
                HStack(spacing: CASpacing.l.value) {
                    Toggle("Enable switching", isOn: .constant(true)).frame(width: 200)
                    Toggle("Smoothing", isOn: .constant(false)).frame(width: 200)
                    Toggle("Disabled", isOn: .constant(true)).frame(width: 200).disabled(true)
                }
                .toggleStyle(.caSwitch)
                .font(.system(size: 14))
            }

            HStack(alignment: .top, spacing: CASpacing.l.value) {
                section("Confidence rings — menu panel / main strip / editor") {
                    HStack(spacing: CASpacing.s.value) {
                        ConfidenceRing(value: 1, tint: .caTint(.blue), spec: .menuPanel, accessibilityLabel: "Home, confidence 100 percent")
                        ConfidenceRing(value: 0.97, tint: Color.ca(.accent), spec: .mainStrip, accessibilityLabel: "Office, confidence 97 percent, active")
                        ConfidenceRing(value: 0.42, tint: .caTint(.orange), spec: .mainStrip, accessibilityLabel: "Travel, confidence 42 percent")
                        ConfidenceRing(value: 0.08, tint: .caTint(.purple), spec: .mainStrip, accessibilityLabel: "Cafe, confidence 8 percent")
                        ConfidenceRing(value: 0.75, tint: .caTint(.pink), spec: .editor, accessibilityLabel: "Confidence 75 percent")
                    }
                }
                section("Status dots — matching / not matching / unknown / disabled") {
                    HStack(spacing: CASpacing.s.value) {
                        ForEach([RuleMatchState.matching, .notMatching, .unknown, .disabled], id: \.self) { state in
                            StatusDot(state: state)
                        }
                    }
                    .frame(height: 40)
                }
            }

            HStack(alignment: .top, spacing: CASpacing.l.value) {
                section("Icon rail — selected / focused / default / hover") {
                    HStack(spacing: CASpacing.xxs.value) {
                        IconRailItem("Rules", systemImage: "list.bullet.rectangle", isSelected: true) {}
                        IconRailItem("General", systemImage: "gearshape", isSelected: true, showsFocus: true) {}
                        IconRailItem("Contexts", systemImage: "circle.hexagongrid", isSelected: false) {}
                        IconRailItem("Actions", systemImage: "bolt", isSelected: false) {}
                            .environment(\.caPreviewInteraction, true)
                    }
                    .padding(CASpacing.xxs.value)
                    .background(RoundedRectangle(cornerRadius: CARadius.s.value).fill(Color.ca(.railBackground)))
                }
                section("Chips") {
                    HStack(spacing: CASpacing.xxs.value) {
                        Chip("Slack", systemImage: "app")
                        Chip("Office-5G", systemImage: "wifi")
                        Chip("Office", tint: .caTint(.blue))
                        Chip("Home", tint: .caTint(.pink))
                    }
                }
            }

            section("App tiles — app / app (remove disabled) / missing app / placeholder") {
                HStack(alignment: .top, spacing: CASpacing.l.value) {
                    AppTilesGrid(
                        items: [
                            AppTileItem(id: 0, title: "Finder", url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")),
                            AppTileItem(id: 1, title: "Missing App", url: nil),
                            AppTileItem(id: 2, title: nil, url: nil),
                        ],
                        canRemove: true,
                        onChoose: { _ in },
                        onRemove: { _ in }
                    )
                    .frame(width: 300)
                    AppTile("Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), canRemove: false) {}
                }
            }

            section("Palette — token / context tint") {
                HStack(spacing: CASpacing.xxs.value) {
                    ForEach(CAColorToken.allCases, id: \.self) { token in
                        VStack(spacing: 2) {
                            swatch(Color(token))
                            swatch(Color.caTint(token))
                        }
                        .help(token.rawValue)
                    }
                }
            }
        }
        .padding(CASpacing.l.value)
        .frame(width: 1040, alignment: .leading)
        .background(Color.ca(.windowBackground))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.ca(.secondaryText))
            content()
        }
    }

    private func buttonRow(hover: Bool, enabled: Bool) -> some View {
        HStack(spacing: CASpacing.s.value) {
            ForEach(variants, id: \.0) { title, variant in
                Button(title) {}
                    .buttonStyle(.ca(variant))
                    // Shows the `.transparent` variant's inherited foreground.
                    .foregroundStyle(Color.ca(.text))
            }
        }
        .disabled(!enabled)
        .environment(\.caPreviewInteraction, hover)
    }

    private func swatch(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: CARadius.xs.value)
            .fill(color)
            .overlay(RoundedRectangle(cornerRadius: CARadius.xs.value).strokeBorder(Color.ca(.border)))
            .frame(width: 40, height: 20)
    }

    private func optionLabel(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(subtitle).font(.system(size: 12)).opacity(0.8)
        }
    }
}
