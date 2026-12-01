import Testing
@testable import ControlAppKit

/// A foreground/background role pair with its minimum WCAG contrast ratio.
struct CAThemeContrastPair: Sendable, CustomTestStringConvertible {
    let foreground: CATheme.Role
    let background: CATheme.Role
    let minimum: Double

    var testDescription: String { "\(foreground) on \(background) >= \(minimum)" }
}

@Suite("ControlApp semantic theme")
struct CAThemeTests {
    static let contrastPairs: [CAThemeContrastPair] = [
        // Body text (4.5:1).
        .init(foreground: .text, background: .panel, minimum: 4.5),
        .init(foreground: .text, background: .windowBackground, minimum: 4.5),
        .init(foreground: .secondaryText, background: .panel, minimum: 4.5),
        .init(foreground: .secondaryText, background: .windowBackground, minimum: 4.5),
        // Disabled text is WCAG-exempt, but still required to reach 3:1.
        .init(foreground: .tertiaryText, background: .panel, minimum: 3),
        .init(foreground: .tertiaryText, background: .windowBackground, minimum: 3),
        .init(foreground: .accentText, background: .accentSoft, minimum: 4.5),
        .init(foreground: .accentText, background: .panel, minimum: 4.5),
        .init(foreground: .onPrimaryButton, background: .primaryButton, minimum: 4.5),
        .init(foreground: .warningText, background: .warningBackground, minimum: 4.5),
        .init(foreground: .warningLink, background: .warningBackground, minimum: 4.5),
        .init(foreground: .danger, background: .panel, minimum: 4.5),
        // Disabled button: tertiary text on the sunken panel (3:1, like other disabled text).
        .init(foreground: .tertiaryText, background: .panelSunken, minimum: 3),
        // Checked option card: body text on accent-soft.
        .init(foreground: .text, background: .accentSoft, minimum: 4.5),
        // Non-text UI (3:1).
        .init(foreground: .accent, background: .panel, minimum: 3),
        .init(foreground: .switchOff, background: .panel, minimum: 3),
    ]

    @Test("All 22 semantic roles are defined")
    func roleCount() {
        #expect(CATheme.Role.allCases.count == 22)
    }

    @Test("Every role except onPrimaryButton has a distinct light and dark colour",
          arguments: CATheme.Role.allCases.filter { $0 != .onPrimaryButton })
    func bothAppearances(role: CATheme.Role) {
        #expect(role.rgb(for: .light) != role.rgb(for: .dark))
    }

    @Test("onPrimaryButton is the same deep teal in both appearances")
    func onPrimaryButtonSharedColour() {
        #expect(CATheme.Role.onPrimaryButton.rgb(for: .light) == CATheme.Role.onPrimaryButton.rgb(for: .dark))
    }

    /// The design table (docs/DESIGN.md), role by role: (role, light, dark).
    static let designTable: [(CATheme.Role, String, String)] = [
        (.windowBackground, "#F3F5F8", "#0B0D12"),
        (.railBackground, "#FFFFFF", "#0F1218"),
        (.panel, "#FFFFFF", "#161A23"),
        (.panelSunken, "#F8F9FB", "#11141B"),
        (.border, "#E3E7ED", "#262B38"),
        (.separator, "#EDF0F4", "#1E2330"),
        (.text, "#0E1116", "#F2F4F8"),
        (.secondaryText, "#5B6372", "#A3A9B8"),
        (.tertiaryText, "#868E9C", "#7D8496"),
        (.accent, "#0D9488", "#2DD4BF"),
        (.accentText, "#0B6B60", "#99F6E4"),
        (.accentSoft, "#E3F8F4", "#153B37"),
        (.accentSoftBorder, "#A7E7DC", "#1F5C55"),
        (.primaryButton, "#14B8A6", "#2DD4BF"),
        (.onPrimaryButton, "#042F2B", "#042F2B"),
        (.ringTrack, "#E5E9F0", "#262B38"),
        (.warningBackground, "#FFF7E6", "#2A2110"),
        (.warningBorder, "#F2D49B", "#5C4513"),
        (.warningText, "#5A3D00", "#FDE7B0"),
        (.warningLink, "#8A5300", "#FCD34D"),
        (.danger, "#B42318", "#F87171"),
        (.switchOff, "#8C94A2", "#606878"),
    ]

    @Test("The design table lists every role once")
    func designTableCoversRoles() {
        #expect(Self.designTable.map(\.0) == CATheme.Role.allCases)
    }

    @Test("Role colours match the design table", arguments: CAThemeTests.designTable)
    func tableValues(role: CATheme.Role, light: String, dark: String) {
        #expect(role.rgb(for: .light) == CARGB(hex: light))
        #expect(role.rgb(for: .dark) == CARGB(hex: dark))
    }

    @Test("Hex parsing accepts upper and lower case, with or without #")
    func hexParsing() {
        #expect(CARGB(hex: "#0D9488") == CARGB(red: 0x0d, green: 0x94, blue: 0x88))
        #expect(CARGB(hex: "0d9488") == CARGB(red: 0x0d, green: 0x94, blue: 0x88))
        #expect(CARGB(hex: "#ffffff") == CARGB(red: 255, green: 255, blue: 255))
    }

    @Test("Hex input that is not exactly six hex digits yields black",
          arguments: ["#FFF", "FFF", "#FF00FF00", "", "#", "#GG0000", "12345", "#1234567", "+12345"])
    func hexParsingInvalid(hex: String) {
        #expect(CARGB(hex: hex) == CARGB(red: 0, green: 0, blue: 0))
    }

    @Test("Contrast ratio of black on white is 21")
    func contrastBlackWhite() {
        let black = CARGB(red: 0, green: 0, blue: 0)
        let white = CARGB(red: 255, green: 255, blue: 255)
        #expect(abs(CATheme.contrastRatio(black, white) - 21) < 1e-9)
        // Order does not matter.
        #expect(abs(CATheme.contrastRatio(white, black) - 21) < 1e-9)
    }

    @Test("Contrast ratio of a colour with itself is 1")
    func contrastEqual() {
        let teal = CARGB(hex: "#0D9488")
        #expect(abs(CATheme.contrastRatio(teal, teal) - 1) < 1e-9)
    }

    @Test("Contrast ratio matches a known WCAG value")
    func contrastKnownValue() {
        // #777777 on white is a well-known 4.48:1.
        let gray = CARGB(hex: "#777777")
        let white = CARGB(red: 255, green: 255, blue: 255)
        #expect(abs(CATheme.contrastRatio(gray, white) - 4.48) < 0.01)
    }

    @Test("Role pairs meet their WCAG contrast minimum",
          arguments: CATheme.Appearance.allCases, CAThemeTests.contrastPairs)
    func contrastPairsMeetMinimum(appearance: CATheme.Appearance, pair: CAThemeContrastPair) {
        let ratio = CATheme.contrastRatio(
            pair.foreground.rgb(for: appearance),
            pair.background.rgb(for: appearance)
        )
        #expect(ratio >= pair.minimum, "\(pair.testDescription) in \(appearance): \(ratio)")
    }
}
