import DaylineModels
import SwiftUI

/// Priority colors plus distinct symbols, so priority never relies on color alone (colorblind-safe).
extension Priority {
    var label: String {
        switch self {
        case .none: String(localized: "None")
        case .low: String(localized: "Low")
        case .medium: String(localized: "Medium")
        case .high: String(localized: "High")
        }
    }

    var symbolName: String {
        switch self {
        case .none: "minus"
        case .low: "exclamationmark"
        case .medium: "exclamationmark.2"
        case .high: "exclamationmark.3"
        }
    }

    var color: Color {
        switch self {
        case .none: .secondary
        case .low: .info
        case .medium: .warning
        case .high: .danger
        }
    }
}
