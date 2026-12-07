import DaylineCore
import DaylineModels
import DaylineParsing
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

#if canImport(UIKit)
    import UIKit
    typealias PlatformViewController = UIViewController
#else
    import AppKit
    typealias PlatformViewController = NSViewController
#endif

/// The share extension (D39): whatever is shared (a page, a link, some text) becomes a task. The title is prefilled
/// and goes through the quick-add parser, so dates, #lists and @tags work; a link is kept in the notes.
@objc(ShareViewController)
final class ShareViewController: PlatformViewController {
    #if canImport(AppKit) && !canImport(UIKit)
        override func loadView() {
            view = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 220))
        }
    #endif

    #if canImport(UIKit)
        override func viewDidLoad() {
            super.viewDidLoad()
            start()
        }
    #else
        override func viewDidLoad() {
            super.viewDidLoad()
            start()
        }
    #endif

    private func start() {
        // The app's theme (D50), from the settings copy in the app-group defaults, as the widgets read it.
        ThemeState.current = SharedStore.settings.themes
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let title = items.compactMap { $0.attributedContentText?.string ?? $0.attributedTitle?.string }.first ?? ""
        let providers = items.flatMap { $0.attachments ?? [] }
        Task {
            let shared = await SharedContent.load(from: providers, fallbackTitle: title)
            show(ShareView(content: shared, onFinish: { [weak self] in self?.finish() }))
        }
    }

    private func show(_ root: ShareView) {
        #if canImport(UIKit)
            let host = UIHostingController(rootView: root)
            addChild(host)
            host.view.frame = view.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(host.view)
            host.didMove(toParent: self)
        #else
            let host = NSHostingView(rootView: root)
            host.frame = view.bounds
            host.autoresizingMask = [.width, .height]
            view.addSubview(host)
        #endif
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}

/// What was shared, reduced to a title and an optional link.
struct SharedContent: Sendable {
    var title: String
    var url: URL?

    @MainActor
    static func load(from providers: [NSItemProvider], fallbackTitle: String) async -> SharedContent {
        var content = SharedContent(title: fallbackTitle, url: nil)
        for provider in providers {
            if content.url == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL
            {
                content.url = url
            } else if content.title.isEmpty,
                provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String
            {
                content.title = text
            }
        }
        content.title = content.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.title.isEmpty { content.title = content.url?.host() ?? "" }
        return content
    }
}

private struct ShareView: View {
    let content: SharedContent
    let onFinish: () -> Void
    @State private var text = ""
    @State private var failed = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    TextField("Task", text: $text, prompt: Text("Task"), axis: .vertical)
                        .labelsHidden()
                        .focused($focused)
                        .onSubmit(add)
                } footer: {
                    Text("Dates, #lists, @tags and !priority work here too.")
                }
                if let url = content.url {
                    Section("Link (saved in the notes)") {
                        Text(url.absoluteString).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                if failed {
                    Text(
                        "Couldn't add that. Give the task a name (a date alone isn't enough), or open Dayline and try again."
                    ).foregroundStyle(Color.danger)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add to Dayline")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onFinish) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onAppear {
            text = content.title
            focused = true
        }
        #if os(macOS)
            .frame(width: 420, height: 240)
        #endif
    }

    @MainActor
    private func add() {
        let settings = SharedStore.settings
        let context = ParserContext(
            now: Date(), calendar: SharedStore.calendar, locale: .autoupdatingCurrent,
            dayEndsAtHour: settings.dayEndsAtHour)
        do {
            guard
                let task = try AddTaskAction.add(
                    text, context: context, tasks: SharedStore.tasks(), organization: SharedStore.organization(),
                    settings: settings)
            else {
                // Text that's only a date ("tomorrow 5pm") leaves no title.
                failed = true
                return
            }
            if let url = content.url {
                task.notesMarkdown = task.notesMarkdown.isEmpty ? url.absoluteString : "\(task.notesMarkdown)\n\n\(url)"
                try SharedStore.container.mainContext.save()
            }
            onFinish()
        } catch {
            failed = true
        }
    }
}
