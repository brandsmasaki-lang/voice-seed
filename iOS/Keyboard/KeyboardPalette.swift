import UIKit

enum KeyboardPalette {
    // Keep the iPad colors independent of the phone’s compact, denser keys.
    static let background = color(0xF5FAF7, 0x34413A, phone: (0xE7F3EC, 0x162B23))
    static let paper = color(0xFDFFFE, 0x404D46, phone: (0xFAFFFC, 0x304C40))
    static let control = color(0xE6F0E9, 0x516158, phone: (0xCFE6D9, 0x3D5E50))
    static let ink = color(0x314D3F, 0xECF4EF, phone: (0x183E30, 0xF3FFF8))
    static let secondaryInk = color(0x52665A, 0xC9D9CE, phone: (0x3A5B4C, 0xD2EADD))
    static let enter = color(0x32614D, 0xACDEC3)
    static let onEnter = color(0xFFFFFF, 0x123728)
    static let mic = color(0xDBEDE1, 0xC4D9CB)
    static let micInk = rgb(0x355844)
    static let phoneRecording = rgb(0x106147)
    static let recording = rgb(0xBADCC7)
    static let onRecording = rgb(0x2D503D)

    private static func color(_ light: Int, _ dark: Int, phone: (Int, Int)? = nil) -> UIColor {
        UIColor { traits in
            let pair = traits.userInterfaceIdiom == .phone ? phone ?? (light, dark) : (light, dark)
            return rgb(traits.userInterfaceStyle == .dark ? pair.1 : pair.0)
        }
    }

    private static func rgb(_ value: Int) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 255) / 255,
                green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}
