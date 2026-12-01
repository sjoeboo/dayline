import SwiftUI

/// A searchable grid of curated SF Symbols for list icons. There's no API to enumerate SF Symbols, so the set is
/// hand-picked for task lists.
struct SymbolPicker: View {
    @Binding var symbolName: String?
    let tint: Color
    /// False while the list uses an emoji instead: nothing is shown selected.
    var isActive = true
    @State private var search = ""

    static let symbols = [
        "list.bullet", "checklist", "tray", "folder", "doc.text", "book", "books.vertical", "bookmark", "graduationcap",
        "pencil", "paintbrush", "hammer", "wrench.and.screwdriver", "gearshape", "briefcase", "building.2", "house",
        "bed.double", "sofa", "lamp.desk", "cart", "bag", "creditcard", "banknote", "giftcard", "gift", "fork.knife",
        "cup.and.saucer", "wineglass", "birthday.cake", "carrot", "leaf", "tree", "pawprint", "dog", "cat", "fish",
        "heart", "cross.case", "pills", "stethoscope", "figure.run", "dumbbell", "bicycle", "sportscourt", "soccerball",
        "car", "airplane", "tram", "ferry", "map", "globe", "suitcase", "camera", "photo", "film", "tv", "music.note",
        "headphones", "gamecontroller", "puzzlepiece", "sparkles", "star", "flag", "bell", "calendar", "clock",
        "alarm", "envelope", "phone", "message", "person", "person.2", "figure.2.and.child.holdinghands",
        "laptopcomputer",
        "desktopcomputer", "iphone", "keyboard", "server.rack", "chevron.left.forwardslash.chevron.right", "terminal",
        "lightbulb", "brain", "atom", "flask", "chart.bar", "chart.pie", "dollarsign.circle", "scissors", "tshirt",
        "shippingbox", "trash", "sun.max", "moon", "cloud", "snowflake", "flame", "drop", "bolt",
    ]

    private var filtered: [String] {
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return Self.symbols }
        return Self.symbols.filter { $0.contains(needle) }
    }

    var body: some View {
        TextField("Search symbols", text: $search, prompt: Text("Search symbols"))
            .labelsHidden()
            .autocorrectionDisabled()
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
            ForEach(filtered, id: \.self) { symbol in
                let isSelected = isActive && symbol == (symbolName ?? "list.bullet")
                Button {
                    // Explicit even for the default, so it sticks on a list whose name starts with an emoji.
                    symbolName = symbol
                } label: {
                    Image(systemName: symbol)
                        .font(.body)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(tint))
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(.quaternary)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
        if filtered.isEmpty {
            Text("No symbols match “\(search)”").foregroundStyle(.secondary)
        }
    }
}
