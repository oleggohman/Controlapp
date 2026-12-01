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
        // Non-text UI (3:1).
        .init(foreground: .accent, background: .panel, minimum: 3),
        .init(foreground: .switchOff, background: .panel, minimum: 3),
    ]

    @Test("All 22 semantic roles are defined")
    func roleCount() {
        #expect(CATheme.Role.allCases.count == 22)
    }

    @Test("Every role has a distinct light and dark colour", arguments: CATheme.Role.allCases)
    func bothAppearances(role: CATheme.Role) {
        let light = role.rgb(for: .light)
        let dark = role.rgb(for: .dark)
        // onPrimaryButton is intentionally the same deep teal in both appearances.
        if role != .onPrimaryButton {
            #expect(light != dark)
        }
    }

    @Test("Role colours match the design table")
    func tableValues() {
        #expect(CATheme.Role.windowBackground.rgb(for: .light) == CARGB(hex: "#F3F5F8"))
        #expect(CATheme.Role.windowBackground.rgb(for: .dark) == CARGB(hex: "#0B0D12"))
        #expect(CATheme.Role.accent.rgb(for: .light) == CARGB(hex: "#0D9488"))
        #expect(CATheme.Role.accent.rgb(for: .dark) == CARGB(hex: "#2DD4BF"))
        #expect(CATheme.Role.onPrimaryButton.rgb(for: .light) == CARGB(hex: "#042F2B"))
        #expect(CATheme.Role.onPrimaryButton.rgb(for: .dark) == CARGB(hex: "#042F2B"))
    }

    @Test("Hex parsing accepts upper and lower case, with or without #")
    func hexParsing() {
        #expect(CARGB(hex: "#0D9488") == CARGB(red: 0x0d, green: 0x94, blue: 0x88))
        #expect(CARGB(hex: "0d9488") == CARGB(red: 0x0d, green: 0x94, blue: 0x88))
        #expect(CARGB(hex: "#ffffff") == CARGB(red: 255, green: 255, blue: 255))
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
