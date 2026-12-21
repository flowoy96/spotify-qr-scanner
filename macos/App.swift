// QR-Karten: CSV importieren, farbige Karten als A4-PDF exportieren.
// Layout und Regeln entsprechen cards/karten.py.
import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers

struct Song {
    let title, artist, year, url: String
}

struct Playlist {
    var songs: [Song] = []
    var skipped: [String] = []
    var check: [String] = []
}

// MARK: - CSV

func parseCSV(_ text: String, delimiter: Character) -> [[String]] {
    var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
    var chars = text.makeIterator()
    var next = chars.next()
    while let c = next {
        next = chars.next()
        if quoted {
            if c != "\"" { field.append(c) }
            else if next == "\"" { field.append("\""); next = chars.next() }
            else { quoted = false }
        } else if c == "\"" && field.isEmpty {
            quoted = true
        } else if c == delimiter {
            row.append(field); field = ""
        } else if c.isNewline {
            row.append(field); field = ""
            rows.append(row); row = []
        } else {
            field.append(c)
        }
    }
    if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
    return rows
}

extension String {
    func firstMatch(_ pattern: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)),
              let range = Range(match.range(at: group), in: self) else { return nil }
        return String(self[range])
    }
}

func readPlaylist(_ file: URL) throws -> Playlist {
    let data = try Data(contentsOf: file)
    // Excel speichert CSV teils nicht als UTF-8.
    var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
    if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
    let header = text.prefix { !$0.isNewline }
    let delimiter: Character = header.filter { $0 == ";" }.count > header.filter { $0 == "," }.count ? ";" : ","
    let rows = parseCSV(text, delimiter: delimiter)
    var result = Playlist()
    guard let names = rows.first else { return result }

    for (index, row) in rows.enumerated().dropFirst() {
        if row.allSatisfy({ $0.isEmpty }) { continue }
        func column(_ keys: String...) -> String {
            for key in keys {
                if let i = names.firstIndex(of: key), i < row.count {
                    let value = row[i].trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty { return value }
                }
            }
            return ""
        }
        let title = column("Track Name", "Titel")
        let artist = column("Artist Name(s)", "Artist Name", "Interpret").replacingOccurrences(of: ";", with: ", ")
        let id = column("Track URI", "Spotify URI", "Track URL", "Link")
            .firstMatch(#"(?:spotify:track:|open\.spotify\.com/(?:intl-\w+/)?track/)([A-Za-z0-9]+)"#, group: 1)
        // Eine eigene Spalte "Jahr" hat Vorrang vor dem Datum von Spotify.
        let override = column("Jahr")
        let date = override.isEmpty ? column("Release Date", "Album Release Date") : override
        let year = date.firstMatch(#"\b(19|20)\d{2}\b"#)
        let line = "Zeile \(index + 1)"

        guard !title.isEmpty, !artist.isEmpty, let id, let year else {
            result.skipped.append("\(line): \(title.isEmpty ? "(ohne Titel)" : title)")
            continue
        }
        let album = column("Album Name", "Album")
        let suspicious = "remaster|best of|greatest|hits|collection|anthology|essential|anniversary|deluxe|re-?issue|sampler|soundtrack"
        if override.isEmpty, "\(title) \(album)".firstMatch(suspicious) != nil {
            result.check.append("\(line): \(year)  \(artist) – \(title)  [\(album)]")
        }
        let clean = title.replacingOccurrences(
            of: #"\s+-\s+[^-]*remaster[^-]*$|\s*[(\[][^)\]]*remaster[^)\]]*[)\]]"#,
            with: "", options: [.regularExpression, .caseInsensitive])
        result.songs.append(Song(title: clean, artist: artist, year: year,
                                 url: "https://open.spotify.com/track/\(id)"))
    }
    return result
}

// MARK: - PDF

enum Cards {
    static let mm: CGFloat = 72 / 25.4
    static let card = 60 * mm
    static let cols = 3, rows = 4, perPage = 12
    static let page = CGRect(x: 0, y: 0, width: 210 * mm, height: 297 * mm)
    static let left = (page.width - CGFloat(cols) * card) / 2
    static let bottom = (page.height - CGFloat(rows) * card) / 2
    static let textWidth = card - 10 * mm
    static let bleed = 1.5 * mm

    static func rgb(_ hex: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    static let dark = rgb(0x15102b)
    static let colors = [0xffd23f, 0xff5d8f, 0x3ec1f3, 0x7ee081, 0xff9f45, 0xb18cff].map(rgb)

    static func cell(_ index: Int, mirrored: Bool) -> CGPoint {
        let row = index / cols
        // Rückseite: Spalten spiegeln, damit sie hinter der Vorderseite liegt.
        let col = mirrored ? cols - 1 - index % cols : index % cols
        return CGPoint(x: left + CGFloat(col) * card, y: bottom + CGFloat(rows - 1 - row) * card)
    }

    static func fill(_ c: CGContext, _ index: Int, mirrored: Bool, _ color: CGColor) {
        let p = cell(index, mirrored: mirrored)
        let row = index / cols
        let col = mirrored ? cols - 1 - index % cols : index % cols
        let l = col == 0 ? bleed : 0, r = col == cols - 1 ? bleed : 0
        let t = row == 0 ? bleed : 0, b = row == rows - 1 ? bleed : 0
        c.setFillColor(color)
        c.fill(CGRect(x: p.x - l, y: p.y - b, width: card + l + r, height: card + b + t))
    }

    static func cutMarks(_ c: CGContext) {
        c.setStrokeColor(gray: 0.4, alpha: 1)
        c.setLineWidth(0.3)
        let gap = 2 * mm, length = 7 * mm
        let top = bottom + CGFloat(rows) * card, right = left + CGFloat(cols) * card
        var lines: [CGPoint] = []
        for i in 0...cols {
            let x = left + CGFloat(i) * card
            lines += [CGPoint(x: x, y: bottom - gap), CGPoint(x: x, y: bottom - gap - length),
                      CGPoint(x: x, y: top + gap), CGPoint(x: x, y: top + gap + length)]
        }
        for i in 0...rows {
            let y = bottom + CGFloat(i) * card
            lines += [CGPoint(x: left - gap, y: y), CGPoint(x: left - gap - length, y: y),
                      CGPoint(x: right + gap, y: y), CGPoint(x: right + gap + length, y: y)]
        }
        c.strokeLineSegments(between: lines)
    }

    /// QR-Code als Vektorpfad, damit er in jeder Druckauflösung scharf bleibt.
    static func qrPath(_ text: String, in rect: CGRect) -> CGPath {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        let image = filter.outputImage!
        let n = Int(image.extent.width)
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        CIContext().render(image, toBitmap: &pixels, rowBytes: n * 4, bounds: image.extent,
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let dark = (0..<n * n).filter { pixels[$0 * 4] < 128 }.map { (col: $0 % n, row: $0 / n) }
        // Den weißen Rand des Generators abschneiden.
        let first = dark.map { min($0.col, $0.row) }.min()!
        let last = dark.map { max($0.col, $0.row) }.max()!
        let step = rect.width / CGFloat(last - first + 1)
        let path = CGMutablePath()
        for m in dark {
            path.addRect(CGRect(x: rect.minX + CGFloat(m.col - first) * step,
                                y: rect.maxY - CGFloat(m.row - first + 1) * step,
                                width: step, height: step))
        }
        return path
    }

    static func front(_ c: CGContext, _ url: String, _ index: Int) {
        fill(c, index, mirrored: false, dark)
        let p = cell(index, mirrored: false)
        let heights: [CGFloat] = [4, 7, 5, 9, 6, 8, 4, 7, 5]
        for (i, h) in heights.enumerated() {
            c.setFillColor(colors[i % colors.count])
            let x = p.x + card / 2 + (CGFloat(i) - CGFloat(heights.count) / 2) * 3 * mm + 0.5 * mm
            let height = h * 0.7 * mm
            c.fill(CGRect(x: x, y: p.y + 3 * mm, width: 2 * mm, height: height))
            c.fill(CGRect(x: x, y: p.y + card - 3 * mm - height, width: 2 * mm, height: height))
        }
        let box = 40 * mm, size = 33 * mm
        c.setFillColor(gray: 1, alpha: 1)
        c.addPath(CGPath(roundedRect: CGRect(x: p.x + (card - box) / 2, y: p.y + (card - box) / 2, width: box, height: box),
                         cornerWidth: 3 * mm, cornerHeight: 3 * mm, transform: nil))
        c.fillPath()
        c.setFillColor(dark)
        c.addPath(qrPath(url, in: CGRect(x: p.x + (card - size) / 2, y: p.y + (card - size) / 2, width: size, height: size)))
        c.fillPath()
    }

    /// Zentriert den Text in höchstens zwei Zeilen, verkleinert bei Bedarf.
    static func text(_ c: CGContext, _ string: String, size: CGFloat, bold: Bool = false, center: CGPoint) {
        var size = size
        var lines: [CTLine] = []
        while true {
            let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
            func line(_ s: String) -> CTLine {
                CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
                    .font: font, .init(kCTForegroundColorAttributeName as String): dark]))
            }
            func width(_ s: String) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line(s), nil, nil, nil)) }
            var wrapped: [String] = [], current = ""
            for word in string.split(separator: " ") {
                let candidate = current.isEmpty ? String(word) : "\(current) \(word)"
                if !current.isEmpty && width(candidate) > textWidth {
                    wrapped.append(current)
                    current = String(word)
                } else {
                    current = candidate
                }
            }
            wrapped.append(current)
            lines = wrapped.map(line)
            if size <= 5 || (wrapped.count <= 2 && wrapped.allSatisfy { width($0) <= textWidth }) { break }
            size -= 0.5
        }
        let first = center.y + CGFloat(lines.count - 1) * size * 0.6 - size * 0.35
        for (i, line) in lines.enumerated() {
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            c.textPosition = CGPoint(x: center.x - width / 2, y: first - CGFloat(i) * size * 1.2)
            CTLineDraw(line, c)
        }
    }

    static func write(_ songs: [Song], to target: URL) throws {
        let data = NSMutableData()
        var box = page
        guard let consumer = CGDataConsumer(data: data),
              let c = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for start in stride(from: 0, to: songs.count, by: perPage) {
            let batch = Array(songs[start..<min(start + perPage, songs.count)])
            c.beginPDFPage(nil)
            cutMarks(c)
            for (i, song) in batch.enumerated() { front(c, song.url, i) }
            c.endPDFPage()
            c.beginPDFPage(nil)
            // Erst alle Flächen, dann die Texte, damit kein Überstand Schrift verdeckt.
            for i in batch.indices { fill(c, i, mirrored: true, colors[(start + i) % colors.count]) }
            for (i, song) in batch.enumerated() {
                let p = cell(i, mirrored: true)
                let x = p.x + card / 2
                text(c, song.artist, size: 11, center: CGPoint(x: x, y: p.y + 48 * mm))
                text(c, song.year, size: 34, bold: true, center: CGPoint(x: x, y: p.y + 30 * mm))
                text(c, song.title, size: 11, center: CGPoint(x: x, y: p.y + 12 * mm))
            }
            c.endPDFPage()
        }
        c.closePDF()
        try data.write(to: target, options: .atomic)
    }
}

// MARK: - Oberfläche

struct ContentView: View {
    @State private var playlist: Playlist?
    @State private var name = ""
    @State private var message = ""

    var body: some View {
        VStack(spacing: 16) {
            if let playlist {
                Text("\(playlist.songs.count) Karten aus \(name)").font(.title2.bold())
                if !playlist.check.isEmpty || !playlist.skipped.isEmpty {
                    List {
                        notes("Jahr bitte prüfen (in der CSV in Spalte „Jahr“ korrigieren)", playlist.check)
                        notes("Übersprungen (Titel, Interpret, Jahr oder Link fehlt)", playlist.skipped)
                    }
                }
            } else {
                Spacer()
                Image(systemName: "qrcode").font(.system(size: 64))
                Text("CSV hierher ziehen oder importieren")
                Spacer()
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            HStack {
                Button("CSV importieren …", action: openFile).keyboardShortcut("o")
                Button("Als PDF exportieren …", action: export)
                    .keyboardShortcut("e")
                    .disabled(playlist?.songs.isEmpty ?? true)
            }
            Text("Drucken: doppelseitig, an langer Kante spiegeln, Skalierung 100 %")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 380)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            load(url)
            return true
        }
    }

    @ViewBuilder func notes(_ title: String, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            Section(title) {
                ForEach(lines, id: \.self) { Text($0).textSelection(.enabled) }
            }
        }
    }

    func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    func load(_ url: URL) {
        do {
            let result = try readPlaylist(url)
            playlist = result
            name = url.lastPathComponent
            message = result.songs.isEmpty ? "Keine verwendbaren Lieder in der Datei gefunden." : ""
        } catch {
            message = "Datei konnte nicht gelesen werden: \(error.localizedDescription)"
        }
    }

    func export() {
        guard let songs = playlist?.songs else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "karten.pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Cards.write(songs, to: url)
            message = "Gespeichert: \(url.lastPathComponent)"
            NSWorkspace.shared.open(url)
        } catch {
            message = "Export fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct CardsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("QR-Karten", id: "main") { ContentView() }
    }
}

@main
enum Main {
    static func main() throws {
        // Ohne Fenster: QRKarten --export playlist.csv karten.pdf
        let args = CommandLine.arguments
        if args.count == 4, args[1] == "--export" {
            let playlist = try readPlaylist(URL(fileURLWithPath: args[2]))
            (playlist.check + playlist.skipped).forEach { print($0) }
            try Cards.write(playlist.songs, to: URL(fileURLWithPath: args[3]))
            print("\(playlist.songs.count) Karten")
        } else {
            CardsApp.main()
        }
    }
}
