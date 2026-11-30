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
                .foregroundStyle(Color.caText)

            section("Buttons — default / hover / disabled") {
                VStack(alignment: .leading, spacing: CASpacing.s.value) {
                    buttonRow(hover: false, enabled: true)
                    buttonRow(hover: true, enabled: true)
                    buttonRow(hover: false, enabled: false)
                }
                .padding(CASpacing.s.value)
                .background(
                    // Inverted variants are designed for the dark brand surface.
                    RoundedRectangle(cornerRadius: CARadius.m.value, style: .continuous).fill(Color.caBrandSurface)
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
                        Text("Body text inside a ControlApp card with a 2 pt ghost-gray border.")
                            .foregroundStyle(Color.caSecondaryText)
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

            section("Palette") {
                HStack(spacing: CASpacing.xxs.value) {
                    ForEach(CAColorToken.allCases, id: \.self) { token in
                        RoundedRectangle(cornerRadius: CARadius.xs.value)
                            .fill(Color(token))
                            .overlay(RoundedRectangle(cornerRadius: CARadius.xs.value).strokeBorder(Color.caBorder))
                            .frame(width: 40, height: 28)
                            .help(token.rawValue)
                    }
                }
            }
        }
        .padding(CASpacing.l.value)
        .frame(width: 1040, alignment: .leading)
        .background(Color.caSecondarySurface)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.caSecondaryText)
            content()
        }
    }

    private func buttonRow(hover: Bool, enabled: Bool) -> some View {
        HStack(spacing: CASpacing.s.value) {
            ForEach(variants, id: \.0) { title, variant in
                Button(title) {}
                    .buttonStyle(.ca(variant))
                    .foregroundStyle(Color(CAColorToken.white))
            }
        }
        .disabled(!enabled)
        .environment(\.caPreviewInteraction, hover)
    }

    private func optionLabel(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(subtitle).font(.system(size: 12)).opacity(0.8)
        }
    }
}
