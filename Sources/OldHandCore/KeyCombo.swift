import Foundation

/// A parsed shortcut such as "cmd+shift+4". Key codes are positions on a US keyboard.
public struct KeyCombo: Equatable {
    public struct Modifiers: OptionSet {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1)
        public static let shift = Modifiers(rawValue: 2)
        public static let option = Modifiers(rawValue: 4)
        public static let control = Modifiers(rawValue: 8)
    }

    public let keyCode: UInt16
    public let modifiers: Modifiers

    static let modifierNames: [String: Modifiers] = [
        "cmd": .command, "command": .command, "shift": .shift,
        "opt": .option, "option": .option, "alt": .option, "ctrl": .control, "control": .control,
    ]

    static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
        "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
        "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31,
        "u": 32, "[": 33, "i": 34, "p": 35, "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39,
        "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48,
        "space": 49, "`": 50, "delete": 51, "backspace": 51, "esc": 53, "escape": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111, "home": 115, "pageup": 116, "end": 119,
        "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    public init(_ text: String) throws {
        var modifiers: Modifiers = []
        var code: UInt16?
        for part in text.lowercased().split(separator: "+", omittingEmptySubsequences: false) {
            let name = part.trimmingCharacters(in: .whitespaces)
            if let modifier = Self.modifierNames[name] {
                modifiers.insert(modifier)
            } else if let hit = Self.codes[name], code == nil {
                code = hit
            } else {
                throw BoardError("\"\(text)\" is not a shortcut. Write it like cmd+shift+4.")
            }
        }
        guard let code else { throw BoardError("\"\(text)\" has no key in it, only modifiers.") }
        self.keyCode = code
        self.modifiers = modifiers
    }
}
