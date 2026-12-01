import Testing
@testable import ControlAppKit

@Suite("ControlApp design tokens")
struct CATokensTests {
    @Test("Each color token has the exact hex from the design system", arguments: [
        (CAColorToken.blue, "#2fa8f7"),
        (.purple, "#5d77f9"),
        (.pink, "#af85f5"),
        (.darkBlue, "#0e1e4d"),
        (.mutedBlue, "#323f68"),
        (.white, "#ffffff"),
        (.black, "#000000"),
        (.ghostGray, "#e4e5eb"),
        (.lightestGray, "#ededed"),
        (.mutedGray, "#ced0d9"),
        (.lightGray, "#aaaebd"),
        (.mediumGray, "#666a80"),
        (.darkMutedGray, "#909090"),
        (.paleBlue, "#eef2fb"),
        (.lightestBlue, "#dfe4fe"),
        (.lightBlue, "#c5d3f4"),
        (.mediumBlue, "#9fb2e8"),
        (.red, "#f96c5d"),
        (.orange, "#f8a23a"),
    ])
    func colorHex(token: CAColorToken, hex: String) {
        #expect(token.hex == hex)
    }

    @Test("All 19 color tokens are defined")
    func colorCount() {
        #expect(CAColorToken.allCases.count == 19)
    }

    @Test("RGB components are derived from hex")
    func rgbComponents() {
        let blue = CAColorToken.blue.rgb
        #expect(blue.red == 0x2f)
        #expect(blue.green == 0xa8)
        #expect(blue.blue == 0xf7)
        let darkBlue = CAColorToken.darkBlue.rgb
        #expect(darkBlue.red == 0x0e)
        #expect(darkBlue.green == 0x1e)
        #expect(darkBlue.blue == 0x4d)
        #expect(CAColorToken.white.rgb == CARGB(red: 255, green: 255, blue: 255))
        #expect(CAColorToken.black.rgb == CARGB(red: 0, green: 0, blue: 0))
    }

    @Test("Unit RGB components are in 0...1")
    func unitComponents() {
        let white = CAColorToken.white.rgb
        #expect(white.redUnit == 1.0)
        #expect(white.greenUnit == 1.0)
        #expect(white.blueUnit == 1.0)
        #expect(CAColorToken.black.rgb.redUnit == 0.0)
    }

    @Test("Color tokens encode by stable kebab-case name")
    func stableRawValues() {
        #expect(CAColorToken.darkBlue.rawValue == "dark-blue")
        #expect(CAColorToken.darkMutedGray.rawValue == "dark-muted-gray")
        #expect(CAColorToken(rawValue: "ghost-gray") == .ghostGray)
    }

    @Test(
        "Context tint is readable (>= 3:1) on panel and accentSoft in both appearances",
        arguments: CAColorToken.allCases, CATheme.Appearance.allCases
    )
    func contextTintContrast(token: CAColorToken, appearance: CATheme.Appearance) {
        let tint = token.contextTint(for: appearance)
        let panel = CATheme.Role.panel.rgb(for: appearance)
        let accentSoft = CATheme.Role.accentSoft.rgb(for: appearance)
        #expect(CATheme.contrastRatio(tint, panel) >= 3)
        #expect(CATheme.contrastRatio(tint, accentSoft) >= 3)
    }

    @Test("Low-contrast tokens map to a readable tint; readable ones keep their palette colour")
    func contextTintMapping() {
        // Too pale for a light panel / too dark for a dark panel: remapped.
        #expect(CAColorToken.white.contextTint(for: .light) != CAColorToken.white.rgb)
        #expect(CAColorToken.ghostGray.contextTint(for: .light) != CAColorToken.ghostGray.rgb)
        #expect(CAColorToken.darkBlue.contextTint(for: .dark) != CAColorToken.darkBlue.rgb)
        #expect(CAColorToken.black.contextTint(for: .dark) != CAColorToken.black.rgb)
        // Already readable: unchanged.
        #expect(CAColorToken.darkBlue.contextTint(for: .light) == CAColorToken.darkBlue.rgb)
        #expect(CAColorToken.white.contextTint(for: .dark) == CAColorToken.white.rgb)
        #expect(CAColorToken.blue.contextTint(for: .dark) == CAColorToken.blue.rgb)
    }

    @Test("Spacing scale")
    func spacing() {
        #expect(CASpacing.allCases.map(\.value) == [4, 8, 16, 24, 32, 40, 48, 64, 80, 96])
    }

    @Test("Radii")
    func radii() {
        #expect(CARadius.allCases.map(\.value) == [4, 16, 20, 32, 40])
    }

    @Test("Durations")
    func durations() {
        #expect(CADuration.allCases.map(\.seconds) == [0.1, 0.15, 0.25, 0.35, 0.5])
    }
}
