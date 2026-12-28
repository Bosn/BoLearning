import AppKit
import SwiftUI

/// Design tokens for the whole interface. The contract and the reasoning are in docs/DESIGN.md.
/// Views take colors, type, radii and spacing from here and write no literals of their own.
enum Theme {
    // MARK: Surfaces

    static let canvas: Color = dynamic(0xF5F3EE, 0x121413)
    static let surface: Color = dynamic(0xFFFFFF, 0x1B1E1C)
    static let sunken: Color = dynamic(0xECE9E1, 0x0C0E0D)
    static let hairline: Color = dynamic(0x1B1D1B, 0xFFFFFF, alpha: 0.10)
    /// The unfilled part of a ring, bar or level meter. Translucent, so it stays visible on a tinted card.
    static let track: Color = dynamic(0x1B1D1B, 0xFFFFFF, alpha: 0.11)

    // MARK: Text

    static let ink: Color = dynamic(0x1B1D1B, 0xECEEE9)
    static let inkSecondary: Color = dynamic(0x5C625C, 0xA3A9A2)
    static let inkTertiary: Color = dynamic(0x8A908A, 0x717771)

    enum Syntax {
        static let keyword: Color = dynamic(0x713A91, 0xE5B7FF)
        static let string: Color = dynamic(0x1B6637, 0xA4D48D)
        static let type: Color = dynamic(0x13665F, 0x74D8C7)
        static let function: Color = dynamic(0x144E94, 0x8CC2FF)
        static let literal: Color = dynamic(0x963F18, 0xF8B176)
        static let comment: Color = dynamic(0x535F56, 0x9BAEA2)
        static let operatorSymbol: Color = dynamic(0x475569, 0xB0B9C7)
    }

    // MARK: Accents

    /// The brand accent: primary actions, progress and selection.
    static let jade: Color = dynamic(0x147566, 0x5EC7AD)
    /// Text and icons on a jade fill.
    static let onAccent: Color = dynamic(0xFFFFFF, 0x0B1A16)
    /// Energy and urgency: streaks, essentials and items due.
    static let ember: Color = dynamic(0xAB4D1F, 0xF2A361)
    static let success: Color = dynamic(0x2F9460, 0x5CCB8F)
    static let caution: Color = dynamic(0xB5790F, 0xE5B454)
    static let danger: Color = dynamic(0xC2432E, 0xF0806B)
    /// Spaced review and memory strength.
    static let review: Color = dynamic(0x6A5ACD, 0xA99DF2)

    /// One tint per course, so a course keeps its color everywhere it appears.
    static let courseTints: [Color] = [
        jade,
        dynamic(0x4355C7, 0x8E9BF0),
        ember,
        dynamic(0x8E3F8A, 0xD48BD0),
        dynamic(0x1F6FA8, 0x6DB7EA),
        dynamic(0x5F7A1E, 0xB2CC6A),
        dynamic(0xB8405E, 0xF08AA3),
        dynamic(0x4E5D6C, 0xA7B5C4),
    ]

    static func tint(for id: UUID) -> Color {
        let bytes = id.uuid
        let index: Int = (Int(bytes.0) + Int(bytes.7) + Int(bytes.15)) % courseTints.count
        return courseTints[index]
    }

    /// The tinted background behind a pill, a selected row or a hero card.
    static func soft(_ color: Color) -> Color { color.opacity(0.14) }

    /// Colors for skill levels 0 (not yet shown) to 5 (expert).
    static let levels: [Color] = [inkTertiary, courseTints[4], jade, courseTints[1], courseTints[3], ember]

    // MARK: Shape and space

    enum Radius {
        static let card: CGFloat = 16
        static let well: CGFloat = 12
        static let control: CGFloat = 10
        static let chip: CGFloat = 8
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    enum Layout {
        static let tutorMinimumWidth: CGFloat = 280
        static let tutorMaximumWidth: CGFloat = 800
        static let tutorResizeWidth: CGFloat = 8
        static let pageMargin: CGFloat = 32
        static let pageWidth: CGFloat = 1080
        static let zenPageWidth: CGFloat = 1320
        static let readingWidth: CGFloat = 700
        static let sidebarWidth: CGFloat = 232
    }

    // MARK: Type

    /// The serif display face. Pass the text when it is learner content, such as a course title or a lesson
    /// heading: the face then follows the script of the text instead of the interface language.
    static func display(_ size: CGFloat, weight: Font.Weight = .bold, for text: String? = nil) -> Font {
        switch DisplayScript(text: text) {
        case .chinese: return Font.custom("Songti SC", size: size).weight(weight)
        case .japanese: return Font.custom("Hiragino Mincho ProN", size: size).weight(weight)
        // macOS ships no Korean serif with a bold weight, so Korean titles use the system face.
        case .korean: return Font.system(size: size, weight: weight)
        case .latin: return Font.system(size: size, weight: weight, design: .serif)
        }
    }

    enum DisplayScript: Equatable {
        case latin, chinese, japanese, korean

        init(text: String?) {
            let interface: DisplayScript = Self.interface
            guard let text, !text.isEmpty else {
                self = interface
                return
            }
            var han: Bool = false
            for scalar in text.unicodeScalars {
                switch scalar.value {
                case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F:
                    self = .korean
                    return
                case 0x3040...0x30FF:
                    self = .japanese
                    return
                case 0x3400...0x4DBF, 0x4E00...0x9FFF:
                    han = true
                default:
                    continue
                }
            }
            // Han characters alone do not say which language they belong to.
            if han {
                self = interface == .japanese ? .japanese : .chinese
            } else {
                self = .latin
            }
        }

        private static var interface: DisplayScript {
            switch AppLanguage.current {
            case "zh-Hans": return .chinese
            case "ja": return .japanese
            case "ko": return .korean
            default: return .latin
            }
        }
    }

    enum Fonts {
        static var display: Font { Theme.display(34) }
        static var title1: Font { Theme.display(26, weight: .semibold) }
        static let title2: Font = .system(size: 20, weight: .semibold)
        static let title3: Font = .system(size: 16, weight: .semibold)
        static let body: Font = .system(size: 14)
        static let bodyStrong: Font = .system(size: 14, weight: .semibold)
        static let reading: Font = .system(size: 16)
        static let callout: Font = .system(size: 13)
        static let caption: Font = .system(size: 12)
        static let eyebrow: Font = .system(size: 11, weight: .semibold)
        private static let codeSize: CGFloat = 13
        static let code: Font = .system(size: codeSize, design: .monospaced)
        static let nativeCode: NSFont = .monospacedSystemFont(ofSize: codeSize, weight: .regular)
    }

    /// Extra leading for lesson text.
    static let readingLineSpacing: CGFloat = 7

    // MARK: Motion

    static func change(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }

    static func progress(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85)
    }

    private static func dynamic(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark: Bool = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex: UInt32 = isDark ? dark : light
            let red: CGFloat = CGFloat((hex >> 16) & 0xFF) / 255
            let green: CGFloat = CGFloat((hex >> 8) & 0xFF) / 255
            let blue: CGFloat = CGFloat(hex & 0xFF) / 255
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        })
    }
}
