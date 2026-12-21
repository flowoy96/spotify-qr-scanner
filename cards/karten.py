# /// script
# requires-python = ">=3.9"
# dependencies = ["reportlab>=4", "qrcode>=7"]
# ///
"""Erzeugt aus einer Playlist-CSV (z. B. von Exportify) druckfertige, farbige QR-Karten.

Aufruf:  uv run karten.py playlist.csv [-o karten.pdf]

Seite 1, 3, 5 ... sind Vorderseiten (QR-Code), Seite 2, 4, 6 ... die Rückseiten.
Drucken: doppelseitig, "an langer Kante spiegeln", Skalierung 100 %.
"""
import argparse
import csv
import re
import sys
from pathlib import Path

import qrcode
from reportlab.lib.colors import HexColor, white
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

CARD = 60 * mm
COLS, ROWS = 3, 4
PER_PAGE = COLS * ROWS
PAGE_W, PAGE_H = A4
LEFT = (PAGE_W - COLS * CARD) / 2
BOTTOM = (PAGE_H - ROWS * CARD) / 2
TEXT_W = CARD - 10 * mm
BLEED = 1.5 * mm  # Farbe ragt am Rand etwas über, damit beim Schneiden nichts weiß blitzt
DARK = HexColor("#15102b")
COLORS = [HexColor(h) for h in ("#ffd23f", "#ff5d8f", "#3ec1f3", "#7ee081", "#ff9f45", "#b18cff")]

SUSPICIOUS = re.compile(
    r"remaster|best of|greatest|hits|collection|anthology|essential|"
    r"anniversary|deluxe|re-?issue|sampler|soundtrack",
    re.IGNORECASE,
)


# Zusätze wie " - Remastered 2011" oder "(2009 Remaster)" gehören nicht auf die Karte.
REMASTER = re.compile(r"\s+-\s+[^-]*remaster[^-]*$|\s*[(\[][^)\]]*remaster[^)\]]*[)\]]", re.IGNORECASE)


def load_font():
    """Arial Unicode (macOS) kann auch Sonderzeichen, sonst Helvetica."""
    path = Path("/System/Library/Fonts/Supplemental/Arial Unicode.ttf")
    if path.exists():
        pdfmetrics.registerFont(TTFont("Karte", str(path)))
        return "Karte"
    return "Helvetica"


def column(row, *names):
    for name in names:
        value = (row.get(name) or "").strip()
        if value:
            return value
    return ""


def track_url(value):
    match = re.search(r"(?:spotify:track:|open\.spotify\.com/(?:intl-\w+/)?track/)([A-Za-z0-9]+)", value)
    return f"https://open.spotify.com/track/{match.group(1)}" if match else None


def read_songs(path):
    with open(path, newline="", encoding="utf-8-sig") as f:
        sample = f.readline()
        f.seek(0)
        delimiter = ";" if sample.count(";") > sample.count(",") else ","
        rows = list(csv.DictReader(f, delimiter=delimiter))

    songs, skipped, check = [], [], []
    for line, row in enumerate(rows, start=2):
        title = column(row, "Track Name", "Titel")
        artist = column(row, "Artist Name(s)", "Artist Name", "Interpret").replace(";", ", ")
        url = track_url(column(row, "Track URI", "Spotify URI", "Track URL", "Link"))
        # Eine eigene Spalte "Jahr" hat Vorrang vor dem Datum von Spotify.
        override = column(row, "Jahr")
        found = re.search(r"\b(19|20)\d{2}\b", override or column(row, "Release Date", "Album Release Date"))
        if not (title and artist and url and found):
            skipped.append(f"Zeile {line}: {title or '(ohne Titel)'}")
            continue
        album = column(row, "Album Name", "Album")
        if not override and SUSPICIOUS.search(f"{title} {album}"):
            check.append(f"Zeile {line}: {found.group(0)}  {artist} – {title}  [{album}]")
        songs.append({"title": REMASTER.sub("", title), "artist": artist, "year": found.group(0), "url": url})
    return songs, skipped, check


def cell(index, mirrored):
    row, col = divmod(index, COLS)
    if mirrored:  # Rückseite: Spalten spiegeln, damit sie hinter der Vorderseite liegt
        col = COLS - 1 - col
    return LEFT + col * CARD, BOTTOM + (ROWS - 1 - row) * CARD


def cut_marks(c):
    """Schnittmarken nur im Seitenrand, damit auf den Karten keine Linien bleiben."""
    c.setStrokeGray(0.4)
    c.setLineWidth(0.3)
    gap, length = 2 * mm, 7 * mm
    top, right = BOTTOM + ROWS * CARD, LEFT + COLS * CARD
    for i in range(COLS + 1):
        x = LEFT + i * CARD
        c.line(x, BOTTOM - gap, x, BOTTOM - gap - length)
        c.line(x, top + gap, x, top + gap + length)
    for i in range(ROWS + 1):
        y = BOTTOM + i * CARD
        c.line(LEFT - gap, y, LEFT - gap - length, y)
        c.line(right + gap, y, right + gap + length, y)


def fill_cell(c, index, mirrored, color):
    """Füllt eine Kartenfläche, an den Außenkanten des Rasters mit Überstand."""
    x, y = cell(index, mirrored)
    row, col = divmod(index, COLS)
    if mirrored:
        col = COLS - 1 - col
    left = BLEED if col == 0 else 0
    right = BLEED if col == COLS - 1 else 0
    top = BLEED if row == 0 else 0
    bottom = BLEED if row == ROWS - 1 else 0
    c.setFillColor(color)
    c.rect(x - left, y - bottom, CARD + left + right, CARD + bottom + top, stroke=0, fill=1)


def draw_front(c, url, index):
    """Dunkle Karte mit bunten Equalizer-Balken und QR-Code auf weißem Feld."""
    fill_cell(c, index, False, DARK)
    x, y = cell(index, mirrored=False)
    heights = (4, 7, 5, 9, 6, 8, 4, 7, 5)
    for i, h in enumerate(heights):
        c.setFillColor(COLORS[i % len(COLORS)])
        bar_x = x + CARD / 2 + (i - len(heights) / 2) * 3 * mm + 0.5 * mm
        c.rect(bar_x, y + 3 * mm, 2 * mm, h * 0.7 * mm, stroke=0, fill=1)
        c.rect(bar_x, y + CARD - 3 * mm - h * 0.7 * mm, 2 * mm, h * 0.7 * mm, stroke=0, fill=1)

    box = 40 * mm
    c.setFillColor(white)
    c.roundRect(x + (CARD - box) / 2, y + (CARD - box) / 2, box, box, 3 * mm, stroke=0, fill=1)

    qr = qrcode.QRCode(error_correction=qrcode.constants.ERROR_CORRECT_M, border=0)
    qr.add_data(url)
    qr.make(fit=True)
    matrix = qr.get_matrix()
    size = 33 * mm
    step = size / len(matrix)
    x0, y0 = x + (CARD - size) / 2, y + (CARD - size) / 2
    path = c.beginPath()
    for r, line in enumerate(matrix):
        for col, dark in enumerate(line):
            if dark:
                path.rect(x0 + col * step, y0 + size - (r + 1) * step, step, step)
    c.setFillColor(DARK)
    c.drawPath(path, stroke=0, fill=1)


def wrap(text, font, size):
    lines, current = [], ""
    for word in text.split():
        candidate = f"{current} {word}".strip()
        if current and pdfmetrics.stringWidth(candidate, font, size) > TEXT_W:
            lines.append(current)
            current = word
        else:
            current = candidate
    return lines + [current]


def draw_text(c, text, font, size, center_x, center_y):
    """Zentriert den Text in höchstens zwei Zeilen, verkleinert bei Bedarf."""
    fits = lambda ls: len(ls) <= 2 and all(pdfmetrics.stringWidth(l, font, size) <= TEXT_W for l in ls)
    lines = wrap(text, font, size)
    while not fits(lines) and size > 5:
        size -= 0.5
        lines = wrap(text, font, size)
    c.setFont(font, size)
    first = center_y + (len(lines) - 1) * size * 0.6 - size * 0.35
    for i, line in enumerate(lines):
        c.drawCentredString(center_x, first - i * size * 1.2, line)


def make_pdf(songs, target):
    font = load_font()
    c = canvas.Canvas(str(target), pagesize=A4)
    c.setTitle("QR-Karten")
    for start in range(0, len(songs), PER_PAGE):
        page = songs[start:start + PER_PAGE]
        cut_marks(c)
        for i, song in enumerate(page):
            draw_front(c, song["url"], i)
        c.showPage()
        # Erst alle Flächen, dann die Texte, damit kein Überstand Schrift verdeckt.
        for i in range(len(page)):
            fill_cell(c, i, True, COLORS[(start + i) % len(COLORS)])
        for i, song in enumerate(page):
            x, y = cell(i, mirrored=True)
            middle = x + CARD / 2
            c.setFillColor(DARK)
            draw_text(c, song["artist"], font, 11, middle, y + 48 * mm)
            draw_text(c, song["year"], "Helvetica-Bold", 34, middle, y + 30 * mm)
            draw_text(c, song["title"], font, 11, middle, y + 12 * mm)
        c.showPage()
    c.save()


def main():
    parser = argparse.ArgumentParser(description="Playlist-CSV zu Spielkarten-PDF")
    parser.add_argument("csv", type=Path)
    parser.add_argument("-o", "--output", type=Path, default=Path("karten.pdf"))
    args = parser.parse_args()

    songs, skipped, check = read_songs(args.csv)
    if skipped:
        print("Übersprungen (Titel, Interpret, Jahr oder Spotify-Link fehlt):", *skipped, sep="\n  ")
    if not songs:
        sys.exit("Keine verwendbaren Lieder in der CSV gefunden.")
    if check:
        print("Jahr bitte prüfen (ggf. in Spalte 'Jahr' korrigieren):", *check, sep="\n  ")
    make_pdf(songs, args.output)
    pages = 2 * ((len(songs) + PER_PAGE - 1) // PER_PAGE)
    print(f"{len(songs)} Karten auf {pages} Seiten: {args.output}")


if __name__ == "__main__":
    main()
