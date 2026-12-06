import SwiftUI
import WidgetKit

@main
struct DaylineWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        UpcomingWidget()
        #if os(iOS)
            TimelineWidget()
        #endif
        NewTaskControl()
    }
}
