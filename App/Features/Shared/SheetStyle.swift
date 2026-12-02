import SwiftUI

extension View {
    /// Every sheet shows its grabber on iOS, so it's clear it can be swiped down (the system hides it by default
    /// unless there are several detents). No-op on macOS, where sheets are dismissed with their buttons.
    func sheetGrabber() -> some View {
        #if os(iOS)
            presentationDragIndicator(.visible)
        #else
            self
        #endif
    }
}
