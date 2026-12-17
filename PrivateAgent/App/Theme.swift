import SwiftUI

// MARK: - 颜色（对照 Android Design.kt）

struct AppPalette {
    let primary: Color
    let onPrimary: Color
    let primaryContainer: Color
    let onPrimaryContainer: Color
    let secondary: Color
    let secondaryContainer: Color
    let onSecondaryContainer: Color
    let tertiary: Color
    let tertiaryContainer: Color
    let background: Color
    let onBackground: Color
    let surface: Color
    let onSurface: Color
    let surfaceContainerLow: Color
    let surfaceContainer: Color
    let surfaceContainerHigh: Color
    let surfaceContainerHighest: Color
    let surfaceVariant: Color
    let onSurfaceVariant: Color
    let outline: Color
    let outlineVariant: Color
    let error: Color

    static let day = AppPalette(
        primary: Color(hex: 0xFF0067EA), onPrimary: .white,
        primaryContainer: Color(hex: 0xFFE9F1FF), onPrimaryContainer: Color(hex: 0xFF164DB8),
        secondary: Color(hex: 0xFF08795F), secondaryContainer: Color(hex: 0xFFDEF7ED),
        onSecondaryContainer: Color(hex: 0xFF00634D),
        tertiary: Color(hex: 0xFFAD5007), tertiaryContainer: Color(hex: 0xFFFFEEDD),
        background: .white, onBackground: Color(hex: 0xFF141518),
        surface: .white, onSurface: Color(hex: 0xFF141518),
        surfaceContainerLow: Color(hex: 0xFFF6F6F8), surfaceContainer: Color(hex: 0xFFF2F2F5),
        surfaceContainerHigh: Color(hex: 0xFFEAEDF2), surfaceContainerHighest: Color(hex: 0xFFE2E6EC),
        surfaceVariant: Color(hex: 0xFFF2F4F7), onSurfaceVariant: Color(hex: 0xFF626873),
        outline: Color(hex: 0xFF797F89), outlineVariant: Color(hex: 0xFFE1E4EA),
        error: Color(hex: 0xFFBD3039)
    )

    static let night = AppPalette(
        primary: Color(hex: 0xFF8EB6FF), onPrimary: Color(hex: 0xFF022D63),
        primaryContainer: Color(hex: 0xFF1D3454), onPrimaryContainer: Color(hex: 0xFFC5DBFF),
        secondary: Color(hex: 0xFF68DDC1), secondaryContainer: Color(hex: 0xFF143D34),
        onSecondaryContainer: Color(hex: 0xFF96F4D9),
        tertiary: Color(hex: 0xFFFFB777), tertiaryContainer: Color(hex: 0xFF482E1A),
        background: Color(hex: 0xFF111111), onBackground: Color(hex: 0xFFF3F4F7),
        surface: Color(hex: 0xFF111111), onSurface: Color(hex: 0xFFF3F4F7),
        surfaceContainerLow: Color(hex: 0xFF191919), surfaceContainer: Color(hex: 0xFF252525),
        surfaceContainerHigh: Color(hex: 0xFF292B31), surfaceContainerHighest: Color(hex: 0xFF30343B),
        surfaceVariant: Color(hex: 0xFF24272C), onSurfaceVariant: Color(hex: 0xFFAEB4C0),
        outline: Color(hex: 0xFF989EA9), outlineVariant: Color(hex: 0xFF383B41),
        error: Color(hex: 0xFFFF99A0)
    )
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = AppPalette.day
}

extension EnvironmentValues {
    var palette: AppPalette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// MARK: - 字号（对照 appTypography）

enum AppType {
    static let headlineMedium = Font.system(size: 28, weight: .semibold)
    static let headlineSmall = Font.system(size: 24, weight: .semibold)
    static let titleLarge = Font.system(size: 21, weight: .semibold)
    static let titleMedium = Font.system(size: 17, weight: .semibold)
    static let titleSmall = Font.system(size: 15, weight: .semibold)
    static let bodyLarge = Font.system(size: 16, weight: .regular)
    static let bodyMedium = Font.system(size: 15, weight: .regular)
    static let bodySmall = Font.system(size: 13, weight: .regular)
    static let labelLarge = Font.system(size: 15, weight: .medium)
    static let labelMedium = Font.system(size: 13, weight: .medium)
    static let labelSmall = Font.system(size: 12, weight: .medium)

    // 行高（pt），用于多行文本 lineSpacing 近似
    static let bodyLargeLineHeight: CGFloat = 26
    static let bodyMediumLineHeight: CGFloat = 23
    static let bodySmallLineHeight: CGFloat = 20
    static let titleSmallLineHeight: CGFloat = 22
}

// MARK: - 圆角（对照 Shapes）

enum AppRadius {
    static let extraSmall: CGFloat = 14
    static let small: CGFloat = 18
    static let medium: CGFloat = 20
    static let large: CGFloat = 24
    static let extraLarge: CGFloat = 30
    static let field: CGFloat = 18
}

// MARK: - 动画曲线（对照各处 spring / tween）

enum AppMotion {
    static let press = Animation.spring(response: 0.68, dampingFraction: 0.7)
    static let switchKnob = Animation.spring(response: 0.8, dampingFraction: 0.6)
    static let pageIn = Animation.easeOut(duration: 0.29)
    static let pageInFade = Animation.easeOut(duration: 0.205)
    static let pageOut = Animation.easeOut(duration: 0.2)
    static let pageOutFade = Animation.easeOut(duration: 0.145)
    static let send = Animation.spring(response: 0.65, dampingFraction: 0.54)
    static let composer = Animation.spring(response: 0.92, dampingFraction: 0.49)
    static let reveal = Animation.spring(response: 0.9, dampingFraction: 0.435)
    static let revealFade = Animation.easeOut(duration: 0.165)
    static let revealOut = Animation.easeOut(duration: 0.185)
    static let revealOutFade = Animation.easeOut(duration: 0.12)
    static let chevron = Animation.spring(response: 0.82, dampingFraction: 0.46)
}

// MARK: - 环境读取

struct PaletteReader<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let content: (AppPalette) -> Content
    init(@ViewBuilder content: @escaping (AppPalette) -> Content) {
        self.content = content
    }
    var body: some View {
        content(scheme == .dark ? .night : .day)
    }
}
