import DaylineModels
import SwiftUI

extension View {
    /// Under a named theme (D50), a list or form drops its system background for the theme's canvas, and its rows
    /// take the theme's card color. Under the system theme, nothing changes.
    func themedBackground() -> some View { modifier(ThemeModifier(kind: .background)) }

    /// The theme's card color behind inset-grouped rows (apply to a `Section` or row); nothing under the system theme
    /// or when `enabled` is false (sidebar-style lists, whose rows have no background of their own).
    @ViewBuilder
    func themedRowBackground(_ enabled: Bool = true) -> some View {
        if enabled { modifier(ThemeModifier(kind: .rowBackground)) } else { self }
    }

    /// The theme's canvas behind a plain (non-list) view, edge to edge; nothing under the system theme.
    func themedCanvas() -> some View { modifier(ThemeModifier(kind: .canvas)) }

    /// Plain-list rows that sit straight on the canvas (no card): under a named theme their system row background
    /// would show as white or black stripes over it.
    func themedClearRowBackground() -> some View { modifier(ThemeModifier(kind: .clearRowBackground)) }

    /// A bar along an edge of a screen (the agenda's tray): the system bar material, or under a named theme its card
    /// color, so it doesn't read as a gray strip on a tinted canvas.
    func themedBar() -> some View { modifier(ThemeModifier(kind: .bar)) }
}

/// The themed helpers above. Light and dark can use different themes, one of them possibly the system's (D50), so
/// whether to theme depends on the color scheme, not just the setting.
private struct ThemeModifier: ViewModifier {
    enum Kind { case background, rowBackground, canvas, clearRowBackground, bar }

    let kind: Kind
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        let system = ThemeState.current.isSystem(dark: colorScheme == .dark)
        switch kind {
        case .background where !system:
            content.scrollContentBackground(.hidden).background(Color.daylineCanvas)
        case .rowBackground where !system:
            content.listRowBackground(Color.daylineCard)
        case .canvas where !system:
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.daylineCanvas.ignoresSafeArea())
        case .clearRowBackground where !system:
            content.listRowBackground(Color.clear)
        case .bar:
            if system {
                content.background(.bar)
            } else {
                content.background(Color.daylineCard.ignoresSafeArea(edges: .bottom))
            }
        default:
            content
        }
    }
}

/// A grouped `Form` in the theme's colors (D50): canvas behind, card-colored rows. Use it in place of `Form` on every
/// screen, so a new section can't come out in system colors. (A `Group`'s modifiers reach each child, so every
/// section takes the row background.)
struct ThemedForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            Group { content }.themedRowBackground()
        }
        .themedBackground()
    }
}
