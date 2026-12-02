import SwiftUI
import WidgetKit

@main
struct DaylineWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        UpcomingWidget()
        NewTaskControl()
    }
}
