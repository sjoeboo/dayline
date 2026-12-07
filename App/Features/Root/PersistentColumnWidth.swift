import DaylineCore
import SwiftUI

/// A split-view column on the Mac that reopens at the width the user last dragged it to (issue #15).
///
/// SwiftUI doesn't remember `NavigationSplitView` or inspector widths across launches, and `RootView` builds a new
/// split view whenever the selection moves in or out of the agenda, which also resets them. Each column records its
/// width in the device-local `SettingsKey.columnWidths` dictionary and passes it back as the ideal width.
/// The stored value is read once per view identity and written without invalidating the view, so a drag never fights
/// the width it is setting. Only widths reported while the mouse is down are kept: the split view also resizes the
/// columns itself while laying out a rebuilt split view (switching to or from the agenda, a new list), and keeping
/// those made the sidebar's width drift from view to view.
enum SplitColumn: String {
    case sidebar, taskList, inspector, listWindow

    /// Below this a reported width is a collapse or a layout pass, not a choice worth keeping.
    var minimum: CGFloat {
        switch self {
        case .sidebar: 200
        case .taskList, .listWindow: 280
        case .inspector: 280
        }
    }

    var defaultIdeal: CGFloat {
        switch self {
        case .sidebar: 260
        case .taskList, .listWindow: 340
        case .inspector: 320
        }
    }

    var storedWidth: CGFloat? {
        let widths = UserDefaults.standard.dictionary(forKey: SettingsKey.columnWidths) as? [String: Double]
        return widths?[rawValue].map { CGFloat($0) }
    }

    func store(_ width: CGFloat) {
        guard width >= minimum else { return }
        var widths = UserDefaults.standard.dictionary(forKey: SettingsKey.columnWidths) as? [String: Double] ?? [:]
        let rounded = width.rounded()
        guard widths[rawValue] != rounded else { return }
        widths[rawValue] = rounded
        UserDefaults.standard.set(widths, forKey: SettingsKey.columnWidths)
    }
}

extension View {
    /// `navigationSplitViewColumnWidth` (or `inspectorColumnWidth`) with a remembered ideal width. Mac only; iOS keeps
    /// the system's column sizing.
    func persistentColumnWidth(_ column: SplitColumn) -> some View {
        modifier(PersistentColumnWidth(column: column))
    }
}

private struct PersistentColumnWidth: ViewModifier {
    let column: SplitColumn
    /// Read once: later writes go straight to UserDefaults so they don't re-render the column mid-drag.
    @State private var ideal: CGFloat

    init(column: SplitColumn) {
        self.column = column
        _ideal = State(initialValue: max(column.storedWidth ?? column.defaultIdeal, column.minimum))
    }

    func body(content: Content) -> some View {
        #if os(macOS)
            sized(content)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { width in
                    // A divider drag; not the split view's own layout passes.
                    guard NSEvent.pressedMouseButtons & 1 == 1 else { return }
                    column.store(width)
                }
        #else
            content
        #endif
    }

    @ViewBuilder
    private func sized(_ content: Content) -> some View {
        if column == .inspector {
            content.inspectorColumnWidth(min: column.minimum, ideal: ideal)
        } else {
            content.navigationSplitViewColumnWidth(min: column.minimum, ideal: ideal)
        }
    }
}
