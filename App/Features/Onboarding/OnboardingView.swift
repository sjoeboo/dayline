import DaylineCore
import SwiftUI

/// Three short cards shown once per device (prompt 18): quick-add syntax, the end-of-day rollover, calendars.
/// Skippable; never shown for in-memory runs (UI tests, demos).
struct OnboardingView: View {
    let onFinish: () -> Void
    @State private var page = 0

    private let cards: [Card] = [
        Card(
            symbol: "text.cursor", title: "Type it like you'd say it",
            body:
                "Dates, times, repeats, lists, tags and priority go right in the title. Tap a highlight to undo just that part.",
            example: "standup every weekday 9:30 @work #Office !2"),
        Card(
            symbol: "moon.stars", title: "Yesterday doesn't pile up",
            body:
                "When your day ends (4 AM unless you change it), Dayline asks what to do with anything unfinished: today, tomorrow, another day, or leave it.",
            example: nil),
        Card(
            symbol: "calendar", title: "Your calendar, alongside",
            body:
                "The Agenda shows tasks next to your calendars, read-only. Dismiss an event in Dayline without touching the calendar itself.",
            example: nil),
    ]

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                Button("Skip", action: onFinish)
                    .opacity(page < cards.count - 1 ? 1 : 0)
                    .accessibilityHidden(page == cards.count - 1)
            }
            TabView(selection: $page) {
                ForEach(cards.indices, id: \.self) { index in
                    CardView(card: cards[index]).tag(index)
                }
            }
            #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
            #else
                .tabViewStyle(.automatic)
            #endif
            Button {
                if page < cards.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    onFinish()
                }
            } label: {
                Text(page < cards.count - 1 ? "Next" : "Get Started").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .themedCanvas()
        #if os(macOS)
            .frame(width: 460, height: 440)
        #endif
    }

    struct Card {
        let symbol: String
        let title: LocalizedStringKey
        let body: LocalizedStringKey
        let example: String?
    }

    private struct CardView: View {
        let card: Card

        var body: some View {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: card.symbol)
                        .font(.system(size: 56, weight: .regular))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text(card.title).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(card.body).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    if let example = card.example {
                        Text(example)
                            .font(.body.monospaced())
                            .padding(12)
                            .frame(maxWidth: .infinity)
                            .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("Example: \(example)")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

#Preview {
    OnboardingView {}
}
