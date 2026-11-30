import Testing
@testable import ControlPlaneKit

@Suite("CloudZone design tokens")
struct CZTokensTests {
    @Test("Each color token has the exact hex from the design system", arguments: [
        (CZColorToken.blue, "#2fa8f7"),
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
    func colorHex(token: CZColorToken, hex: String) {
        #expect(token.hex == hex)
    }

    @Test("All 19 color tokens are defined")
    func colorCount() {
        #expect(CZColorToken.allCases.count == 19)
    }

    @Test("RGB components are derived from hex")
    func rgbComponents() {
        let blue = CZColorToken.blue.rgb
        #expect(blue.red == 0x2f)
        #expect(blue.green == 0xa8)
        #expect(blue.blue == 0xf7)
        let darkBlue = CZColorToken.darkBlue.rgb
        #expect(darkBlue.red == 0x0e)
        #expect(darkBlue.green == 0x1e)
        #expect(darkBlue.blue == 0x4d)
        #expect(CZColorToken.white.rgb == CZRGB(red: 255, green: 255, blue: 255))
        #expect(CZColorToken.black.rgb == CZRGB(red: 0, green: 0, blue: 0))
    }

    @Test("Unit RGB components are in 0...1")
    func unitComponents() {
        let white = CZColorToken.white.rgb
        #expect(white.redUnit == 1.0)
        #expect(white.greenUnit == 1.0)
        #expect(white.blueUnit == 1.0)
        #expect(CZColorToken.black.rgb.redUnit == 0.0)
    }

    @Test("Color tokens encode by stable kebab-case name")
    func stableRawValues() {
        #expect(CZColorToken.darkBlue.rawValue == "dark-blue")
        #expect(CZColorToken.darkMutedGray.rawValue == "dark-muted-gray")
        #expect(CZColorToken(rawValue: "ghost-gray") == .ghostGray)
    }

    @Test("Spacing scale")
    func spacing() {
        #expect(CZSpacing.allCases.map(\.value) == [4, 8, 16, 24, 32, 40, 48, 64, 80, 96])
    }

    @Test("Radii")
    func radii() {
        #expect(CZRadius.allCases.map(\.value) == [4, 16, 20, 32, 40])
    }

    @Test("Durations")
    func durations() {
        #expect(CZDuration.allCases.map(\.seconds) == [0.1, 0.15, 0.25, 0.35, 0.5])
    }
}
