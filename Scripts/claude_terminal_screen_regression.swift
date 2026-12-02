import Foundation

// The engine reads Claude's /usage panel off a model of the terminal screen
// (Patches/EngineClaudeUsageScreen.patch) instead of off the raw stream. The
// CLI redraws only the cells that changed, so the stream alone loses letters
// the screen already held.

private func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("Claude terminal screen regression failed: \(message)\n").utf8))
    exit(1)
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fail(message) }
}

private func screen(_ stream: String, rows: Int = 50, columns: Int = 160) -> String {
    var screen = ClaudeTerminalScreen(rows: rows, columns: columns)
    screen.feed(Data(stream.utf8))
    return screen.text
}

/// What the engine read before: the stream with its escape codes removed.
private func stripped(_ stream: String) -> String {
    let codes = try! NSRegularExpression(pattern: "\u{1B}\\[[0-?]*[ -/]*[@-~]")
    return codes.stringByReplacingMatches(in: stream, range: NSRange(stream.startIndex..., in: stream), withTemplate: "")
}

let esc = "\u{1B}"

// The failure as it happened: a login warning two rows above the typed
// command put the panel's "Current session" on the warning's row and its
// reset time on the command's. Where the old row had the same letter in the
// same cell ("Your" / "Current", "/usage" / "Resets") the CLI jumped over it.
let startup = "\(esc)[2J\(esc)[H"
    + "⚠ Your login expires in 3 days · run /login to renew\r\n"
    + "\r\n"
    + "❯ /usage"
let panel = "\r\(esc)[2A \(esc)[3GCur\(esc)[7Gent session\(esc)[K"
    + "\r\(esc)[1B\(esc)[3G███████████▌\(esc)[54G23%\(esc)[58Gused"
    + "\r\(esc)[1B \(esc)[3GRe\(esc)[6Gets\(esc)[10G4:50pm\(esc)[17G(Europe/Paris)\(esc)[K"
    + "\r\(esc)[2B\(esc)[3GCurrent\(esc)[11Gweek\(esc)[16G(all\(esc)[21Gmodels)"
    + "\r\(esc)[1B\(esc)[3G█████████████████\(esc)[54G34%\(esc)[58Gused"
    + "\r\(esc)[1B\(esc)[3GResets\(esc)[10GDec\(esc)[14G4,\(esc)[17G7am\(esc)[21G(Europe/Paris)"
let shown = screen(startup + panel)
// A bar from column 3 and its percentage at column 54, as the CLI places them.
func bar(_ blocks: String, _ value: String) -> String {
    "  " + blocks + String(repeating: " ", count: 51 - blocks.count) + value
}
require(shown == [
    "  Current session",
    bar("███████████▌", "23% used"),
    "  Resets 4:50pm (Europe/Paris)",
    "  Current week (all models)",
    bar("█████████████████", "34% used"),
    "  Resets Dec 4, 7am (Europe/Paris)",
].joined(separator: "\n"), "the usage panel as shown, with the letters the stream stepped over:\n\(shown)")
let read = stripped(panel)
require(read.contains("Curent session") && read.contains("Reets4:50pm(Europe/Paris)") && !read.contains("Resets4:50pm"),
        "the stream alone spells the session label and its reset with letters missing")
// The panel drawn on an empty screen, with nothing fed before: letters the
// stream stepped over are not there to be read. The screen must have been
// fed everything since launch.
require(screen(panel).contains("Re ets 4:50pm"), "a screen fed only part of the stream cannot know the rest")

// Reads cut characters and escape sequences anywhere.
let bytes = Data((startup + panel).utf8)
for size in [1, 2, 3, 5, 7, 64] {
    var pieces = ClaudeTerminalScreen()
    var offset = 0
    while offset < bytes.count {
        let end = min(bytes.count, offset + size)
        pieces.feed(bytes.subdata(in: offset..<end))
        offset = end
    }
    require(pieces.text == shown, "the screen does not depend on where the reads were cut (\(size) bytes at a time)")
}
print("PASS | Claude terminal screen: the usage panel reads whole where the stream skipped letters already shown")

// Titles, modes and keyboard protocols draw nothing; colors do not move the cursor.
require(screen("\(esc)]0;✳ Claude Code\u{07}\(esc)[?2026h\(esc)[?25l\(esc)[>1u\(esc)[38;5;246mResets\(esc)[39m 7am\(esc)(B")
            == "Resets 7am", "title, modes and colors")
require(screen("\(esc)]8;;https://example.com\(esc)\\link\(esc)]8;;\(esc)\\") == "link", "a string command ended by ESC \\")
// Erasing: to the end of the line, the whole line, below the cursor, everything.
require(screen("abcdef\r\(esc)[3C\(esc)[K") == "abc" && screen("abcdef\(esc)[2K") == "" && screen("abcdef\(esc)[4G\(esc)[1K") == "    ef",
        "erase in line")
require(screen("one\r\ntwo\r\nthree\(esc)[2;2H\(esc)[J") == "one\nt" && screen("one\r\ntwo\(esc)[2J") == ""
            && screen("one\r\ntwo\r\nthree\(esc)[2;2H\(esc)[1J") == "  o\nthree", "erase in display")
// Cursor moves stop at the edges; a saved position is returned to.
require(screen("\(esc)[99;99Hz", rows: 3, columns: 10) == String(repeating: " ", count: 9) + "z"
            && screen("ab\(esc)[9Dc\(esc)[9Ad") == "cd",
        "moves are clamped to the screen")
require(screen("ab\(esc)7\r\nlower\(esc)8c\(esc)[s\(esc)[5;1Hx\(esc)[ud") == "abcd\nlower\nx", "save and restore the cursor")
// A full line wraps to the next; the bottom line scrolls the screen up.
require(screen("abcdefgh", rows: 4, columns: 5) == "abcde\nfgh" && screen("abcde\rX", rows: 4, columns: 5) == "Xbcde",
        "wrap at the last column, not before")
require(screen("1\r\n2\r\n3\r\n4\r\n5", rows: 3, columns: 5) == "3\n4\n5" && screen("1\r\n2\r\n3\(esc)[H\(esc)M0", rows: 3, columns: 5) == "0\n1\n2",
        "scrolling at the bottom and the top")
require(screen("a\r\nb\r\nc\(esc)[2;1H\(esc)[L") == "a\nb\nc" && screen("a\r\nb\r\nc\(esc)[2;1H\(esc)[Lx") == "a\nx\nb\nc"
            && screen("a\r\nb\r\nc\(esc)[1;1H\(esc)[2M") == "c", "insert and delete lines")
require(screen("abcdef\r\(esc)[2C\(esc)[2P") == "abef" && screen("abcdef\r\(esc)[2C\(esc)[2@") == "ab  cdef"
            && screen("abcdef\r\(esc)[2C\(esc)[3X") == "ab   f", "delete, insert and erase characters")
// Wide characters take two cells, so a later column lands where the terminal puts it.
require(screen("你好\(esc)[6Gx\(esc)[1G\(esc)[Ky") == "y" && screen("你好\(esc)[5Gx") == "你好x" && screen("你好\r\(esc)[1Ca") == " a好",
        "wide characters")
// The alternate screen hides the main one and gives it back.
require(screen("main\(esc)[?1049h\(esc)[Halt") == "alt" && screen("main\(esc)[?1049h\(esc)[Halt\(esc)[?1049l!") == "main!",
        "alternate screen")
print("PASS | Claude terminal screen: erasing, moves, wrapping, scrolling, wide characters and the alternate screen")
