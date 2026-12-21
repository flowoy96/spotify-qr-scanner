# spotify-qr-scanner

QR-Code-Scanner für Spotify-Lieder.

## Selbst hosten

Die [docker-compose.yml](docker-compose.yml) nutzt das fertige Image (amd64 und arm64), es muss nichts gebaut werden. In Portainer: neuen Stack anlegen und den Inhalt der Datei einfügen. Ohne Portainer:

```bash
docker compose up -d
```

Danach auf dem Handy `https://<IP-des-Servers>:8443` öffnen. Die Warnung zum selbstsignierten Zertifikat einmal bestätigen. Auf dem Handy muss die Spotify-App installiert sein.

Die Live-Kamera funktioniert in Browsern nur über HTTPS (oder `localhost`). Über `http://<IP>:8080` bleibt der Knopf „Code fotografieren“. Mit eigener Domain einen Reverse Proxy auf Port 8080 setzen.

### Selbst bauen

```bash
docker compose -f docker-compose.yml -f docker-compose.build.yml up -d --build
```

## QR-Karten erzeugen

Aus einer CSV (z. B. von [Exportify](https://exportify.net)) entsteht ein farbiges A4-PDF. Benötigt [uv](https://docs.astral.sh/uv/).

```bash
uv run cards/karten.py playlist.csv -o karten.pdf
```

Doppelseitig drucken, „an langer Kante spiegeln“, Skalierung 100 %. Eine Spalte `Jahr` in der CSV überschreibt das Datum von Spotify.

## Mac-App

Dasselbe als Fenster-App: CSV importieren, PDF exportieren. Bauen (benötigt Xcode, ab macOS 13):

```bash
sh macos/build.sh
```

Danach liegt `QR-Karten.app` im Ordner `macos/`.
