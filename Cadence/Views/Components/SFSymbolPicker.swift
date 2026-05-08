import SwiftUI

struct SFSymbolPicker: View {
    @Binding var selectedSymbol: String
    @Binding var selectedColor: NamedColor
    var onDone: () -> Void

    @State private var searchText = ""

    private var filteredSymbols: [String] {
        if searchText.isEmpty { return Self.curatedSymbols }
        let query = searchText.lowercased()
        return Self.curatedSymbols.filter { $0.lowercased().contains(query) }
    }

    var body: some View {
        VStack(spacing: 12) {
            // Preview
            HStack {
                Image(systemName: selectedSymbol)
                    .font(.title2)
                    .foregroundStyle(selectedColor.color)
                    .frame(width: 40, height: 40)
                    .background(selectedColor.color.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                Spacer()

                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }

            // Search
            TextField("Search symbols", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            // Color palette
            HStack(spacing: 6) {
                ForEach(NamedColor.allCases, id: \.self) { color in
                    Circle()
                        .fill(color.color)
                        .frame(width: 18, height: 18)
                        .overlay {
                            if color == selectedColor {
                                Circle()
                                    .strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 2)
                            }
                        }
                        .onTapGesture { selectedColor = color }
                }
            }

            // Symbol grid
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 4), count: 8), spacing: 4) {
                    ForEach(filteredSymbols, id: \.self) { symbol in
                        Button {
                            selectedSymbol = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 14))
                                .frame(width: 32, height: 32)
                                .background(symbol == selectedSymbol ? selectedColor.color.opacity(0.2) : Color.clear)
                                .foregroundStyle(symbol == selectedSymbol ? selectedColor.color : .secondary)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 300, height: 350)
    }

    // MARK: - Curated Symbols

    static let curatedSymbols: [String] = [
        // Work & Productivity
        "display", "laptopcomputer", "desktopcomputer", "keyboard", "doc.text", "pencil",
        "folder", "tray.full", "archivebox", "paperclip", "link", "terminal",
        "chevron.left.forwardslash.chevron.right", "hammer", "wrench", "gearshape",
        "lightbulb", "brain", "target", "scope", "flag", "bookmark",

        // People & Communication
        "person", "person.2", "person.3", "figure.stand", "figure.wave",
        "bubble.left", "phone", "envelope", "video", "mic",
        "hand.raised", "hand.thumbsup", "hands.clap",

        // Activity & Health
        "figure.walk", "figure.run", "figure.cooldown", "figure.mind.and.body",
        "figure.yoga", "figure.dance", "figure.hiking", "figure.basketball",
        "figure.soccer", "figure.tennis", "figure.strengthtraining.traditional",
        "figure.flexibility", "figure.pilates", "figure.rolling",
        "heart", "heart.fill", "bolt.heart", "waveform.path.ecg",
        "bed.double", "lungs", "eye",

        // Media & Music
        "music.note", "music.note.list", "headphones", "hifispeaker",
        "play.circle", "pause.circle", "radio", "pianokeys",
        "guitars", "music.mic", "music.quarternote.3",

        // Nature & Weather
        "leaf", "tree", "mountain.2", "water.waves", "flame",
        "sun.max", "moon", "cloud", "snowflake", "wind",
        "drop", "sparkles",

        // Objects & Tools
        "cup.and.saucer", "mug", "fork.knife", "cart",
        "bag", "creditcard", "banknote", "gift",
        "paintbrush", "scissors", "ruler", "level",
        "camera", "photo", "map", "globe",

        // Shapes & Symbols
        "circle", "square", "triangle", "diamond", "hexagon",
        "star", "star.fill", "heart.circle", "shield",
        "bell", "tag", "pin", "mappin",
        "clock", "clock.fill", "timer", "stopwatch",
        "calendar", "hourglass", "alarm",

        // Arrows & Navigation
        "arrow.up", "arrow.right", "arrow.clockwise",
        "arrow.triangle.2.circlepath", "repeat", "shuffle",
        "chart.bar", "chart.line.uptrend.xyaxis", "chart.pie",

        // Technology
        "wifi", "antenna.radiowaves.left.and.right", "bolt",
        "battery.100", "cpu", "memorychip",
        "externaldrive", "opticaldiscdrive", "server.rack",
        "network", "lock", "key",

        // Misc
        "gamecontroller", "puzzlepiece", "die.face.5",
        "airplane", "car", "bicycle", "bus",
        "house", "building.2", "book", "graduationcap",
        "stethoscope", "cross.case", "pill",
        "atom", "function", "number",
    ]
}
