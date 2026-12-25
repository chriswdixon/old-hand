import Foundation

public enum TileKind: String, Codable, CaseIterable {
    case button, clock, volume, micLevel, micMeter, nowPlaying, player, timer, pomodoro, stats, battery, weather, calendar
}

public enum ActionKind: String, Codable, CaseIterable {
    case playPause, next, previous
    case volumeUp, volumeDown, muteToggle, micToggle
    case openApp, openURL, keys, typeText, shortcut
    case setVolume, soundOutput
    case quitApp, openFolder, hideOthers
    case darkMode, focus, keepAwake, lock, displayOff, screenshot
    case screenshotFile, sleep, brightnessUp, brightnessDown
    case page

    public var needsValue: Bool {
        switch self {
        case .openApp, .openURL, .keys, .typeText, .shortcut, .page, .setVolume, .quitApp, .openFolder: return true
        default: return false
        }
    }
}

public struct Tile: Codable, Equatable {
    public var id: String
    public var x: Int, y: Int, w: Int, h: Int
    public var kind: TileKind
    public var label: String?
    public var icon: String?
    public var action: ActionKind?
    /// Meaning depends on the tile: an app name, a URL, a key combo, minutes, a time zone, "lat,lon", calendar names.
    public var value: String?
    /// By name or bundle identifier. For keyboard shortcuts, the app to bring forward first. For links, the app whose icon to borrow.
    public var app: String?
    /// For an on/off button: what the second press does. The first press does the action above.
    public var offAction: ActionKind?
    public var offValue: String?
    public var offApp: String?
    /// "full" lets the icon take the whole button. Nil is a small icon with the label under it.
    public var iconSize: String?
    /// For the icon "image": which saved picture. See Store.saveImage.
    public var image: String?

    /// The app whose icon this tile can show.
    public var iconApp: String? { action == .openApp || action == .quitApp ? value : action == .keys || action == .openURL ? app : nil }

    public init(_ id: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ kind: TileKind = .button,
                label: String? = nil, icon: String? = nil, action: ActionKind? = nil, value: String? = nil, app: String? = nil, iconSize: String? = nil) {
        self.id = id; self.x = x; self.y = y; self.w = w; self.h = h
        self.kind = kind; self.label = label; self.icon = icon; self.action = action; self.value = value; self.app = app; self.iconSize = iconSize
    }
}

public struct Page: Codable, Equatable {
    public var id: String
    public var name: String
    public var cols: Int
    public var rows: Int
    public var tiles: [Tile]
    /// Pads turn to this page while one of these is in front on the Mac. Names or bundle identifiers, with commas.
    public var apps: String?

    public init(id: String, name: String, cols: Int, rows: Int, tiles: [Tile]) {
        self.id = id; self.name = name; self.cols = cols; self.rows = rows; self.tiles = tiles
    }
}

/// What a tablet may change: which page each tile is on, where it sits, how big it is, how many rows a page has, and the theme.
public struct Layout: Decodable {
    public struct Spot: Decodable { let id: String; let x: Int, y: Int, w: Int, h: Int }
    public struct Sheet: Decodable { let id: String; let rows: Int?; let tiles: [Spot] }
    public let revision: Int
    public let theme: String?
    public let pages: [Sheet]
}

public struct BoardError: Error, CustomStringConvertible {
    public let description: String
    public init(_ text: String) { description = text }
}

public struct Board: Codable, Equatable {
    public static let themes = ["bench", "chalk", "linen", "tide", "ink", "walnut", "adder", "phosphor", "blueprint", "gazette", "sherbet", "arcade", "custom"]

    public var theme: String
    public var pages: [Page]

    public init(theme: String, pages: [Page]) { self.theme = theme; self.pages = pages }

    public func tile(_ id: String) -> Tile? {
        for page in pages { if let hit = page.tiles.first(where: { $0.id == id }) { return hit } }
        return nil
    }

    /// The first page that wants the app in front. `names` is everything that app goes by.
    public func page(for names: [String]) -> String? {
        let names = Set(names.map { $0.lowercased() })
        return pages.first { page in
            (page.apps ?? "").split(separator: ",").contains { names.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
        }?.id
    }

    public var follows: Bool { pages.contains { !($0.apps ?? "").trimmingCharacters(in: .whitespaces).isEmpty } }

    public var kinds: Set<TileKind> { Set(pages.flatMap { $0.tiles.map(\.kind) }) }

    /// The copy a pad receives. What a button does stays on the Mac: a pad only ever learns its label.
    public func redacted() -> Board {
        var copy = self
        for p in copy.pages.indices {
            copy.pages[p].apps = nil
            for t in copy.pages[p].tiles.indices {
                let tile = copy.pages[p].tiles[t]
                let harmless = tile.action == .page || [.clock, .timer, .pomodoro].contains(tile.kind)
                if !harmless { copy.pages[p].tiles[t].value = nil }
                copy.pages[p].tiles[t].app = nil
                copy.pages[p].tiles[t].offValue = nil
                copy.pages[p].tiles[t].offApp = nil
                copy.pages[p].tiles[t].image = nil
            }
        }
        return copy
    }

    /// The same tiles in new places. Throws unless every tile is there exactly once.
    public func arranged(_ layout: Layout) throws -> Board {
        let spots = layout.pages.flatMap(\.tiles).map(\.id), mine = pages.flatMap { $0.tiles.map(\.id) }
        guard layout.pages.map(\.id) == pages.map(\.id), spots.sorted() == mine.sorted() else {
            throw BoardError("That layout does not match this board.")
        }
        var copy = self
        if let theme = layout.theme { copy.theme = theme }
        for (p, sheet) in layout.pages.enumerated() {
            if let rows = sheet.rows { copy.pages[p].rows = rows }
            copy.pages[p].tiles = sheet.tiles.compactMap { spot in
                guard var tile = tile(spot.id) else { return nil }
                tile.x = spot.x; tile.y = spot.y; tile.w = spot.w; tile.h = spot.h
                return tile
            }
        }
        return copy
    }

    public func validate() throws {
        guard Board.themes.contains(theme) else { throw BoardError("Unknown theme \"\(theme)\".") }
        guard (1...50).contains(pages.count) else { throw BoardError("A board needs between 1 and 50 pages.") }
        let pageIDs = Set(pages.map(\.id))
        guard pageIDs.count == pages.count else { throw BoardError("Two pages share an id.") }
        var seen = Set<String>()
        for page in pages {
            guard !page.name.isEmpty, page.name.count <= 40 else { throw BoardError("Page names must be 1 to 40 characters.") }
            guard (1...12).contains(page.cols), (1...12).contains(page.rows) else {
                throw BoardError("\"\(page.name)\" must have 1 to 12 columns and rows.")
            }
            guard (page.apps ?? "").count <= 500 else { throw BoardError("\"\(page.name)\" lists too many apps.") }
            var taken = Set<Int>()
            for tile in page.tiles {
                let name = tile.label ?? tile.id
                guard !tile.id.isEmpty, tile.id.count <= 64, seen.insert(tile.id).inserted else {
                    throw BoardError("Tile ids must be unique.")
                }
                // Each bound is checked alone first, so the sums below cannot overflow.
                guard (0..<page.cols).contains(tile.x), (0..<page.rows).contains(tile.y),
                      (1...page.cols).contains(tile.w), (1...page.rows).contains(tile.h),
                      tile.x + tile.w <= page.cols, tile.y + tile.h <= page.rows else {
                    throw BoardError("\"\(name)\" does not fit on \"\(page.name)\".")
                }
                for x in tile.x..<(tile.x + tile.w) {
                    for y in tile.y..<(tile.y + tile.h) where !taken.insert(y * 12 + x).inserted {
                        throw BoardError("\"\(name)\" overlaps another tile on \"\(page.name)\".")
                    }
                }
                guard (tile.label ?? "").count <= 60, (tile.icon ?? "").count <= 16, (tile.value ?? "").count <= 2000, (tile.app ?? "").count <= 200,
                      (tile.offValue ?? "").count <= 2000, (tile.offApp ?? "").count <= 200 else {
                    throw BoardError("\"\(name)\" has a label, icon, value or app that is too long.")
                }
                guard [nil, "full"].contains(tile.iconSize) else { throw BoardError("\"\(name)\" has an icon size Old Hand does not know.") }
                if tile.icon == "image" || tile.image != nil {
                    guard let image = tile.image, Store.isImageID(image) else { throw BoardError("\"\(name)\" has no picture yet. Choose one, or pick another icon.") }
                }
                try validate(tile, name: name, pageIDs: pageIDs)
                if let off = tile.offAction {
                    guard tile.kind == .button, tile.action != .page, off != .page else { throw BoardError("\"\(name)\" cannot be an on/off button.") }
                    var second = tile
                    second.action = off; second.value = tile.offValue
                    try validate(second, name: name + " (off)", pageIDs: pageIDs)
                }
            }
        }
    }

    private func validate(_ tile: Tile, name: String, pageIDs: Set<String>) throws {
        let value = tile.value ?? ""
        switch tile.kind {
        case .button:
            guard let action = tile.action else { throw BoardError("\"\(name)\" has no action.") }
            if action.needsValue && value.isEmpty { throw BoardError("\"\(name)\" is missing its value.") }
            if action == .openURL { _ = try Board.checkedURL(value) }
            if action == .keys { _ = try KeyCombo(value) }
            if action == .setVolume {
                guard let level = Int(value), (0...100).contains(level) else { throw BoardError("\"\(name)\" needs a volume from 0 to 100.") }
            }
            if action == .openFolder && !(value.hasPrefix("/") || value.hasPrefix("~/")) {
                throw BoardError("\"\(name)\" needs a whole path, like ~/Downloads.")
            }
            if action == .page && !pageIDs.contains(value) { throw BoardError("\"\(name)\" opens a page that does not exist.") }
        case .clock:
            if !value.isEmpty && TimeZone(identifier: value) == nil { throw BoardError("\"\(value)\" is not a time zone. Try Europe/Paris.") }
        case .timer, .pomodoro:
            if !value.isEmpty {
                guard let minutes = Int(value), (1...600).contains(minutes) else { throw BoardError("\"\(name)\" needs 1 to 600 minutes.") }
            }
        case .weather:
            // Numbers have to be a real spot. Anything with letters, or a postal code, is looked up when the weather is.
            let numbers = value.contains(",") && !value.contains(where: \.isLetter)
            guard numbers ? Board.coordinates(value) != nil : value.trimmingCharacters(in: .whitespaces).count > 1, value.count <= 200 else {
                throw BoardError("\"\(name)\" needs a place, like Chicago, IL.")
            }
        case .volume, .micLevel, .micMeter, .nowPlaying, .player, .stats, .battery, .calendar: break
        }
    }

    public static func coordinates(_ text: String) -> (Double, Double)? {
        let parts = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, (-90...90).contains(parts[0]), (-180...180).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }

    /// App links (slack://, zoommtg://) are fine. Schemes that reach the disk or run script are not.
    public static func checkedURL(_ text: String) throws -> URL {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), !scheme.isEmpty,
              !["file", "javascript", "data", "applescript"].contains(scheme) else {
            throw BoardError("\"\(text)\" is not a link Old Hand can open.")
        }
        return url
    }

    public static let starter = Board(theme: "bench", pages: [
        Page(id: "home", name: "Home", cols: 6, rows: 4, tiles: [
            Tile("clock", 0, 0, 3, 2, .clock),
            Tile("now", 3, 0, 3, 1, .nowPlaying),
            Tile("prev", 3, 1, 1, 1, label: "Back", icon: "previous", action: .previous),
            Tile("play", 4, 1, 1, 1, label: "Play", icon: "play", action: .playPause),
            Tile("next", 5, 1, 1, 1, label: "Skip", icon: "next", action: .next),
            Tile("mic", 0, 2, 2, 2, label: "Microphone", icon: "mic", action: .micToggle),
            Tile("vol", 2, 2, 1, 2, .volume, label: "Volume"),
            Tile("safari", 3, 2, 1, 1, label: "Safari", icon: "app", action: .openApp, value: "Safari"),
            Tile("notes", 4, 2, 1, 1, label: "Notes", icon: "app", action: .openApp, value: "Notes"),
            Tile("desk", 5, 2, 1, 1, label: "Desk", icon: "folder", action: .page, value: "desk"),
            Tile("shot", 3, 3, 1, 1, label: "Snip", icon: "camera", action: .screenshot),
            Tile("dark", 4, 3, 1, 1, label: "Dark mode", icon: "moon", action: .darkMode),
            Tile("lock", 5, 3, 1, 1, label: "Lock", icon: "lock", action: .lock),
        ]),
        Page(id: "desk", name: "Desk", cols: 6, rows: 4, tiles: [
            Tile("focus", 0, 0, 3, 2, .pomodoro, label: "Focus", value: "25"),
            Tile("tea", 3, 0, 3, 2, .timer, label: "Tea", value: "4"),
            Tile("stats", 0, 2, 3, 2, .stats, label: "This Mac"),
            Tile("utc", 3, 2, 2, 1, .clock, label: "UTC", value: "UTC"),
            Tile("awake", 5, 2, 1, 1, label: "Stay awake", icon: "cup", action: .keepAwake),
            Tile("undo", 3, 3, 1, 1, label: "Undo", icon: "key", action: .keys, value: "cmd+z"),
            Tile("screen", 4, 3, 1, 1, label: "Screen off", icon: "screen", action: .displayOff),
            Tile("home2", 5, 3, 1, 1, label: "Home", icon: "folder", action: .page, value: "home"),
        ]),
    ])
}
