import DaylineModels
import SwiftUI

extension View {
    /// Under a named theme (D50), a list or form drops its system background for the theme's canvas, and its rows
    /// take the theme's card color. Under the system theme, nothing changes.
    @ViewBuilder
    func themedBackground() -> some View {
        if ThemeState.current == .system {
            self
        } else {
            scrollContentBackground(.hidden)
                .background(Color.daylineCanvas)
        }
    }

    /// The theme's card color behind inset-grouped rows (apply to a `Section` or row); nothing under the system theme
    /// or when `enabled` is false (sidebar-style lists, whose rows have no background of their own).
    @ViewBuilder
    func themedRowBackground(_ enabled: Bool = true) -> some View {
        if ThemeState.current == .system || !enabled {
            self
        } else {
            listRowBackground(Color.daylineCard)
        }
    }

    /// The theme's canvas behind a plain (non-list) view, edge to edge; nothing under the system theme.
    @ViewBuilder
    func themedCanvas() -> some View {
        if ThemeState.current == .system {
            self
        } else {
            frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.daylineCanvas.ignoresSafeArea())
        }
    }

    /// Plain-list rows that sit straight on the canvas (no card): under a named theme their system row background
    /// would show as white or black stripes over it.
    @ViewBuilder
    func themedClearRowBackground() -> some View {
        if ThemeState.current == .system {
            self
        } else {
            listRowBackground(Color.clear)
        }
    }

    /// A bar along an edge of a screen (the agenda's tray): the system bar material, or under a named theme its card
    /// color, so it doesn't read as a gray strip on a tinted canvas.
    @ViewBuilder
    func themedBar() -> some View {
        if ThemeState.current == .system {
            background(.bar)
        } else {
            background(Color.daylineCard.ignoresSafeArea(edges: .bottom))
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
