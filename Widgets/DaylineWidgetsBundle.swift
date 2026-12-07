import SwiftUI
import WidgetKit

@main
struct DaylineWidgetsBundle: WidgetBundle {
    init() {
        // Dynamic colors read the theme at draw time; providers refresh it with each timeline (D50).
        ThemeState.current = SharedStore.settings.themes
    }

    var body: some Widget {
        TodayWidget()
        UpcomingWidget()
        #if os(iOS)
            TimelineWidget()
        #endif
        NewTaskControl()
    }
}
