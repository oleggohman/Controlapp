import SwiftUI
import ControlPlaneKit

/// Static showcase of every CloudZone component and state; rendered by `SnapshotTool gallery`.
public struct CZComponentGallery: View {
    public init() {}

    private let variants: [(String, CZButtonVariant)] = [
        ("Primary", .primary), ("Secondary", .secondary), ("Inverted", .inverted),
        ("Inv. transparent", .invertedTransparent), ("Transparent", .transparent), ("Link", .link),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            Text("CloudZone components")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.czText)

            section("Buttons — default / hover / disabled") {
                VStack(alignment: .leading, spacing: CZSpacing.s.value) {
                    buttonRow(hover: false, enabled: true)
                    buttonRow(hover: true, enabled: true)
                    buttonRow(hover: false, enabled: false)
                }
                .padding(CZSpacing.s.value)
                .background(
                    // Inverted variants are designed for the dark brand surface.
                    RoundedRectangle(cornerRadius: CZRadius.m.value, style: .continuous).fill(Color.czBrandSurface)
                )
            }

            section("Button sizes") {
                HStack(spacing: CZSpacing.s.value) {
                    Button("Small") {}.buttonStyle(.cz(.primary, size: .small))
                    Button("Normal") {}.buttonStyle(.cz(.primary, size: .normal))
                    Button("Large") {}.buttonStyle(.cz(.primary, size: .large))
                    Button("Huge") {}.buttonStyle(.cz(.primary, size: .huge))
                }
            }

            section("Inputs — empty / filled / focused / disabled") {
                HStack(spacing: CZSpacing.s.value) {
                    CZTextField("Context name", text: .constant(""))
                    CZTextField("Context name", text: .constant("Home"))
                    CZTextField("SSID", text: .constant("Office-5G"))
                        .environment(\.czPreviewInteraction, true)
                    CZTextField("Disabled", text: .constant("Read only"))
                        .disabled(true)
                }
            }

            section("Card and alerts") {
                HStack(alignment: .top, spacing: CZSpacing.s.value) {
                    CZCard("Card title") {
                        Text("Body text inside a CloudZone card with a 2 pt ghost-gray border.")
                            .foregroundStyle(Color.czSecondaryText)
                    }
                    VStack(spacing: CZSpacing.xs.value) {
                        CZAlertBanner(
                            title: "Location access denied",
                            message: "Wi-Fi rules cannot match until access is granted.",
                            actionTitle: "Grant access",
                            action: {}
                        )
                        CZAlertBanner(.warning, title: "Script timed out", message: "Killed after 5 s.")
                        CZAlertBanner(.success, title: "Action ran", message: "“Open Slack” ran successfully.")
                    }
                }
            }

            section("Option cards — unchecked / hover / checked / disabled") {
                HStack(spacing: CZSpacing.s.value) {
                    Toggle(isOn: .constant(false)) { optionLabel("Work", "Office Wi-Fi") }
                    Toggle(isOn: .constant(false)) { optionLabel("Home", "Home Wi-Fi") }
                        .environment(\.czPreviewInteraction, true)
                    Toggle(isOn: .constant(true)) { optionLabel("Travel", "Any network") }
                    Toggle(isOn: .constant(false)) { optionLabel("Disabled", "Not available") }
                        .disabled(true)
                }
                .toggleStyle(.czOptionCard)
            }

            section("Switches") {
                HStack(spacing: CZSpacing.l.value) {
                    Toggle("Enable switching", isOn: .constant(true)).frame(width: 200)
                    Toggle("Smoothing", isOn: .constant(false)).frame(width: 200)
                    Toggle("Disabled", isOn: .constant(true)).frame(width: 200).disabled(true)
                }
                .toggleStyle(.czSwitch)
                .font(.system(size: 14))
            }

            section("Palette") {
                HStack(spacing: CZSpacing.xxs.value) {
                    ForEach(CZColorToken.allCases, id: \.self) { token in
                        RoundedRectangle(cornerRadius: CZRadius.xs.value)
                            .fill(Color(token))
                            .overlay(RoundedRectangle(cornerRadius: CZRadius.xs.value).strokeBorder(Color.czBorder))
                            .frame(width: 40, height: 28)
                            .help(token.rawValue)
                    }
                }
            }
        }
        .padding(CZSpacing.l.value)
        .frame(width: 1040, alignment: .leading)
        .background(Color.czSecondarySurface)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.czSecondaryText)
            content()
        }
    }

    private func buttonRow(hover: Bool, enabled: Bool) -> some View {
        HStack(spacing: CZSpacing.s.value) {
            ForEach(variants, id: \.0) { title, variant in
                Button(title) {}
                    .buttonStyle(.cz(variant))
                    .foregroundStyle(Color(CZColorToken.white))
            }
        }
        .disabled(!enabled)
        .environment(\.czPreviewInteraction, hover)
    }

    private func optionLabel(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(subtitle).font(.system(size: 12)).opacity(0.8)
        }
    }
}
