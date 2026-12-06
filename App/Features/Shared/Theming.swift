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
}
