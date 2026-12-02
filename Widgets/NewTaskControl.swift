import AppIntents
import SwiftUI
import WidgetKit

/// "New Task" as a control (D41): for the Action button (Settings → Action Button → Controls → Dayline), Control
/// Center and the Lock Screen. Opens Dayline on Quick Add.
struct NewTaskControl: ControlWidget {
    static let kind = "NewTaskControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: NewTaskIntent()) {
                Label("New Task", systemImage: "plus.circle.fill")
            }
        }
        .displayName("New Task")
        .description("Opens Dayline's quick add, ready to type.")
    }
}
