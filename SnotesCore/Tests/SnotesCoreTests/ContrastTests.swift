import Testing

@testable import SnotesCore

struct ContrastTests {
    @Test(arguments: [0x000000, 0x1F2A3A, 0x302A20, 0x0000FF])
    func darkColorsTakeLightText(_ rgb: Int) {
        #expect(prefersLightText(onRGB: rgb))
    }

    @Test(arguments: [0xFFFFFF, 0xEDEDED, 0x818B99, 0xFFFF00])
    func lightColorsTakeDarkText(_ rgb: Int) {
        #expect(!prefersLightText(onRGB: rgb))
    }
}
