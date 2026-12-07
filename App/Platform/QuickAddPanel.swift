#if os(macOS)
    import AppKit
    import Carbon.HIToolbox
    import DaylineCore
    import SwiftUI
    import os

    /// A system-wide shortcut through Carbon's `RegisterEventHotKey`, which works in the sandbox and needs no
    /// accessibility permission. One shortcut at a time.
    @MainActor
    final class GlobalHotKey {
        private var ref: EventHotKeyRef?
        /// Called on the main actor when the shortcut is pressed.
        nonisolated(unsafe) static var onPress: (@MainActor () -> Void)?
        private nonisolated(unsafe) static var handlerInstalled = false

        func register(_ shortcut: GlobalShortcut) {
            unregister()
            guard let (keyCode, modifiers) = Self.carbon(shortcut) else { return }
            Self.installHandler()
            let id = EventHotKeyID(signature: OSType(0x4459_4C4E), id: 1)  // "DYLN"
            let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status != noErr {
                // Usually another app owns the shortcut; pick a different one in Settings → General.
                Logger(subsystem: "dev.dayline.Dayline", category: "HotKey")
                    .error("Global shortcut \(shortcut.rawValue, privacy: .public) unavailable (\(status))")
            }
        }

        func unregister() {
            if let ref { UnregisterEventHotKey(ref) }
            ref = nil
        }

        private static func carbon(_ shortcut: GlobalShortcut) -> (UInt32, UInt32)? {
            let space = UInt32(kVK_Space)
            let n = UInt32(kVK_ANSI_N)
            let control = UInt32(controlKey)
            let option = UInt32(optionKey)
            let command = UInt32(cmdKey)
            switch shortcut {
            case .off: return nil
            case .controlOptionSpace: return (space, control | option)
            case .controlSpace: return (space, control)
            case .controlOptionN: return (n, control | option)
            case .optionCommandN: return (n, option | command)
            }
        }

        private static func installHandler() {
            guard !handlerInstalled else { return }
            handlerInstalled = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, _, _ in
                    Task { @MainActor in GlobalHotKey.onPress?() }
                    return noErr
                }, 1, &spec, nil, nil)
        }
    }

    /// A floating panel that can take typing without activating the app, so Quick Add appears over whatever you're in.
    private final class QuickAddPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
        override func cancelOperation(_ sender: Any?) { close() }
    }

    /// The global Quick Add (PROJECT.md §5.4, D38): the shortcut from Settings toggles a floating panel with the
    /// Quick Add field. Return adds and closes; ⌘Return adds and opens the task in Dayline; Esc closes.
    @MainActor
    final class QuickAddPanelController {
        private let hotKey = GlobalHotKey()
        private var panel: NSPanel?
        private let appState: AppState
        private let services: AppServices
        private let settings: SettingsStore

        init(appState: AppState, services: AppServices, settings: SettingsStore) {
            self.appState = appState
            self.services = services
            self.settings = settings
            GlobalHotKey.onPress = { [weak self] in self?.toggle() }
            apply()
        }

        /// Re-registers after a settings change.
        func apply() {
            hotKey.register(GlobalShortcut(rawValue: settings.settings.globalQuickAddShortcut) ?? .off)
        }

        func toggle() {
            if let panel, panel.isVisible {
                panel.close()
            } else {
                show()
            }
        }

        func show() {
            let panel = self.panel ?? makePanel()
            self.panel = panel
            // Fresh content each time, so the field starts empty and focused.
            let content = QuickAddPanelView(
                onDone: { [weak panel] in panel?.close() },
                onOpen: { [weak self, weak panel] id in
                    panel?.close()
                    NSApp.activate()
                    // Its list may not be the one showing.
                    self?.services.open(.task(id))
                }
            )
            .environment(appState)
            .environment(services)
            .environment(settings)
            .modelContext(services.context)
            panel.contentView = NSHostingView(rootView: content)
            panel.setContentSize(NSSize(width: 560, height: 120))
            if let screen = NSScreen.main?.visibleFrame {
                panel.setFrameOrigin(
                    NSPoint(x: screen.midX - panel.frame.width / 2, y: screen.maxY - screen.height * 0.28))
            }
            panel.makeKeyAndOrderFront(nil)
        }

        private func makePanel() -> NSPanel {
            let panel = QuickAddPanel(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 120),
                styleMask: [.nonactivatingPanel, .titled, .closable, .fullSizeContentView], backing: .buffered,
                defer: false)
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
            panel.standardWindowButton(.zoomButton)?.isHidden = true
            return panel
        }
    }

    private struct QuickAddPanelView: View {
        let onDone: () -> Void
        let onOpen: (UUID) -> Void
        @Environment(SettingsStore.self) private var settings

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Label("New Task in Dayline", systemImage: "plus.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                QuickAddField(
                    placement: NewTaskPlacement(priority: settings.settings.defaultPriority), style: .sheet
                ) { task, openDetail in
                    if openDetail { onOpen(task.id) } else { onDone() }
                }
                Text("Return adds · ⌘Return adds and opens · Esc closes")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
            .padding(.top, 26)
            .padding(.bottom, 14)
            .frame(width: 560, alignment: .leading)
        }
    }
#endif
