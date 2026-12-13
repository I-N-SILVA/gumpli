import SwiftUI

enum Theme {
    static let cardWidth: CGFloat = 224
    static let cardSpacing: CGFloat = 18
    static let cornerRadius: CGFloat = 26
    static let cardCorner: CGFloat = 22
    static let headerHeight: CGFloat = 58
    static let fileIconSize: CGFloat = 64

    static let panelTint = Color(nsColor: .windowBackgroundColor)
    static let cardBody = Color(nsColor: .controlBackgroundColor)
    static let cardBorder = Color.black.opacity(0.12)
    static let selection = Color(red: 0.88, green: 0.24, blue: 0.52)
    static let selectedCardRing: CGFloat = 3
    // Leave 43 pt beyond the selected-card ring at either strip edge while
    // preserving the ScrollView's normal clipping behavior.
    static let cardStripHorizontalPadding: CGFloat = 26

    static let chromeTextPrimary = Color(nsColor: .labelColor)
    static let chromeTextSecondary = Color(nsColor: .secondaryLabelColor)
    static let chromeTextTertiary = Color(nsColor: .secondaryLabelColor)

    static let cardTextPrimary = Color(nsColor: .labelColor)
    static let cardTextSecondary = Color(nsColor: .secondaryLabelColor)
    static let cardTextTertiary = Color(nsColor: .secondaryLabelColor)

    static let headerText = Color(nsColor: .labelColor)
    static let headerSubText = Color(nsColor: .secondaryLabelColor)

    static let fieldBG = Color.white.opacity(0.09)
    static let pillBG = Color.white.opacity(0.10)
    static let pillSelected = Color.white.opacity(0.18)
}

extension Date {
    var clipRelative: String {
        let secs = -timeIntervalSinceNow
        switch secs {
        case ..<5:        return String(localized: "Now")
        case ..<60:       return String(localized: "\(Int(secs))s")
        case ..<3600:     return String(localized: "\(Int(secs / 60))m")
        case ..<86_400:   return String(localized: "\(Int(secs / 3600))h")
        case ..<604_800:  return String(localized: "\(Int(secs / 86_400))d")
        default:
            let f = DateFormatter()
            f.dateFormat = "MMM d"
            return f.string(from: self)
        }
    }

    var clipRelativeLong: String {
        let secs = -timeIntervalSinceNow
        if secs < 8 { return String(localized: "Just now") }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: self, relativeTo: Date())
    }
}
