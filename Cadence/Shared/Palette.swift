import SwiftUI

/// The design tokens, split out of `Theme` so the widget extension can compile
/// them without dragging the app in with them.
///
/// `Theme` itself extends this with the pickers and the shared controls, and
/// those reach `DaySummaryLayout` and the rest of the app — so a widget target
/// that listed `Theme.swift` would have to list most of `Cadence/` too. The
/// colours, the radius and the icon set are all a widget actually needs, and
/// they live here. One declaration, so the palette can never drift into two.

extension Color {
    /// Color from a 0xRRGGBB literal.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// A colour by name rather than by value, so it survives a round-trip through
/// JSON — session types, habits and the widget snapshot all store one.
enum NamedColor: String, Codable, CaseIterable {
    case blue, green, purple, orange, red, pink, cyan, teal, indigo, mint, brown, yellow

    var color: Color {
        switch self {
        case .blue: Theme.typeBlue
        case .green: Theme.typeGreen
        case .purple: Theme.typePurple
        case .orange: Theme.typeGold
        case .red: Theme.typeRed
        case .yellow: Theme.typeYellow
        case .pink: Theme.typePink
        case .cyan: Theme.typeCyan
        case .teal: Theme.typeTeal
        case .indigo: Theme.typeIndigo
        case .mint: Theme.typeMint
        case .brown: Theme.typeBrown
        }
    }
}

/// The dark grid-based design language shared by all four modes.
enum Theme {
    /// One corner radius for every rounded element in the app — grid cells,
    /// bars, chips, checkboxes, tiles and inline panels. Single knob so the
    /// whole app's roundness can be re-tuned in one place.
    static let radius: CGFloat = 2

    // Surfaces
    static let background = Color(hex: 0x141414)
    static let surface = Color(hex: 0x1A1A1A)
    /// The phone's Home cards: a step up from the page, the way Fitness sets
    /// its cards off the black behind them.
    static let card = Color(hex: 0x222222)
    static let cardRadius: CGFloat = 16
    static let chip = Color(hex: 0x2E2E2E)
    static let chipPressed = Color(hex: 0x3A3A3A)
    static let cellEmpty = Color(hex: 0x262626)
    /// Empty cell in the column the pointer is hovering over.
    static let cellHover = Color(hex: 0x3D3D3D)
    /// Placeholder fill for an upcoming calendar event on the Day grid — a
    /// step lighter than an empty cell, well short of any session colour.
    static let cellCalendar = Color(hex: 0x3A3A3A)
    /// Placeholder for an upcoming appointment or journey — you won't be at
    /// the desk for it, so it reads a step apart from a meeting.
    static let cellCalendarAway = Color(hex: 0x4E4E4E)
    /// What a widget sits on — as far as we get to say. iOS lays its own
    /// material over `containerBackground`, so what actually renders on a
    /// home screen is a gradient: measured at #292929 at the top of a card
    /// down to #1A1A19 at the bottom, whatever colour is passed in.
    static let widgetBackground = Color(hex: 0x0C0C0C)

    /// The in-app cell colours are tuned against one flat ground (#141414)
    /// and read perfectly there. On a widget they sit on that gradient
    /// instead, and both land inside it: `cellEmpty` (#262626) is *darker*
    /// than the top of the card and lighter than the bottom, so it flips
    /// polarity on the way down and vanishes near the top, and the darker
    /// "not yet lived" grey it used to pair with (#1B1B1B) was a single
    /// level from the bottom of the gradient.
    ///
    /// So the widget's two empty states step outside the band entirely,
    /// which also makes them mean something: a day that happened and holds
    /// nothing sits proud of the card, and one that hasn't happened yet is a
    /// hole in it. Both read at either end of the gradient.
    static let widgetCellEmpty = Color(hex: 0x3A3A3A)
    static let widgetCellFuture = Color(hex: 0x101010)

    static let divider = Color.white.opacity(0.10)
    static let cancelButton = Color(hex: 0x3A3A3A)

    // Text
    static let textPrimary = Color.white
    static let textSecondary = Color(hex: 0x8C8C8C)
    /// A step quieter again. For labels that ride alongside a brighter one and
    /// shouldn't compete with it — the mood and feeling words next to a
    /// session's type name.
    static let textTertiary = Color(hex: 0x6A6A6A)
    /// Text/icons drawn on top of a filled accent or type color.
    static let onFill = Color.black.opacity(0.85)

    // Accent (buttons, selection, habit fills)
    static let accent = Color(hex: 0xD9A03C)
    /// Behind the words a search matched: the accent, thinned so the text
    /// on it still reads.
    static let highlight = accent.opacity(0.4)

    // Entries with no session type behind them carry their own color,
    // matching their icon.
    static let mood = Color(hex: 0xB75D1D)

    // Summary status bands: on target / off target / well off target.
    static let statusGood = Color(hex: 0x3DC24B)
    static let statusWarn = Color(hex: 0xD0982F)
    static let statusBad = Color(hex: 0xDB4747)

    // Session type palette (matches the block-colour reference), extended
    // with six more mixed to the same recipe — mid-bright, slightly muted —
    // so every NamedColor renders as part of one family instead of the six
    // extras falling back to the system colors.
    static let typeBlue = Color(hex: 0x3D5BC4)
    static let typeGold = Color(hex: 0xD0982F)
    static let typeGreen = Color(hex: 0x3DC24B)
    static let typeRed = Color(hex: 0xDB4747)
    static let typePurple = Color(hex: 0x8E22AA)
    static let typeYellow = Color(hex: 0xE8D620)
    static let typeMint = Color(hex: 0x8FC93D)
    static let typeTeal = Color(hex: 0x2FAE9C)
    static let typeCyan = Color(hex: 0x3AA6D9)
    static let typeIndigo = Color(hex: 0x5F55D4)
    static let typePink = Color(hex: 0xD4479C)
    static let typeBrown = Color(hex: 0xA3714A)

    // Sleep mode fills: dim = time asleep, bright = the bed/wake boundary cell
    static let nightDim = Color(hex: 0x3A4A80)
    static let nightBright = Color(hex: 0x5C7BD9)
    static let morningDim = Color(hex: 0x6E551C)
    static let morningBright = Color(hex: 0xDCA232)

    /// SF Symbol name → asset icon, for the fourteen icons that were the
    /// whole set before `IconCatalog` existed. Types and habits saved back
    /// then stored an SF Symbol name; anything picked since stores the asset
    /// name directly, so this map only has to carry the old choices forward.
    static let symbolAssets: [String: String] = [
        "cursorarrow": "IconPointer",
        "video.fill": "IconVideo",
        "pause.fill": "IconPause",
        "cup.and.saucer.fill": "IconCoffee",
        "bolt.fill": "IconZap",
        "face.smiling": "IconSmile",
        "sun.max": "IconSun",
        "moon": "IconMoon",
        "clock": "IconClock",
        "calendar": "IconCalendar",
        "gearshape": "IconSettings",
        "exclamationmark.triangle": "IconAlert",
        "drop": "IconDroplet",
        "heart": "IconHeart",
    ]
}

/// Draws a stored icon choice, whichever of the three things it turns out to
/// be: an asset name from `IconCatalog`, an SF Symbol name saved before the
/// catalog existed (mapped onto the asset that replaced it), or an SF Symbol
/// with no asset behind it at all.
struct TypeIcon: View {
    let symbol: String
    var size: CGFloat = 14

    /// The asset this choice draws, or nil when only SF Symbols can serve it.
    /// Shared with the menu bar, which has to build an NSImage rather than a
    /// view but must land on the same icon.
    static func asset(for symbol: String) -> String? {
        if let mapped = Theme.symbolAssets[symbol] { return mapped }
        return IconCatalog.assetNames.contains(symbol) ? symbol : nil
    }

    var body: some View {
        if let asset = Self.asset(for: symbol) {
            Image(asset)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: symbol)
                .font(.system(size: size * 0.9, weight: .semibold))
                .frame(width: size, height: size)
        }
    }
}
