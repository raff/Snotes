import Foundation

/// Whether white text reads better than black on an sRGB color given as
/// 0xRRGGBB, by the WCAG contrast ratios.
public func prefersLightText(onRGB rgb: Int) -> Bool {
    func linear(_ shift: Int) -> Double {
        let channel = Double(rgb >> shift & 0xFF) / 255
        return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    let luminance = 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    // Where the contrast with white and with black are equal.
    return luminance < 0.179
}
