import UIKit

enum AppTheme {
    // Yukimiru Web uses Spindle primary-green-80/20 for the brand mark.
    static let brandAccent = adaptive(light: 0x237b31, dark: 0xa1d5a7)
    static let brandText = adaptive(light: 0x08121a, dark: 0xffffff)
    static let accent = adaptive(light: 0x087348, dark: 0x80ddb0)
    static let accentForeground = adaptive(light: 0xffffff, dark: 0x000000)
    static let surface = adaptive(light: 0xffffff, dark: 0x191b1a)
    static let groupedBackground = adaptive(light: 0xf7f8f7, dark: 0x131514)
    static let border = adaptive(light: 0xd9dedb, dark: 0x424643)
    static let secondaryText = adaptive(light: 0x535b56, dark: 0xbac1bd)
    static let warning = adaptive(light: 0x795000, dark: 0xffe0a0)
    static let label = adaptive(light: 0x1a1c1b, dark: 0xf4f6f5)

    private static func adaptive(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            let color = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((color >> 16) & 0xff) / 255,
                green: CGFloat((color >> 8) & 0xff) / 255,
                blue: CGFloat(color & 0xff) / 255,
                alpha: 1
            )
        }
    }
}
