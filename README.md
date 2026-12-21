# spotify-qr-scanner

QR-Code-Scanner für Spotify-Lieder.

## Selbst hosten

```bash
docker compose up -d --build
```

Danach auf dem Handy `https://<IP-des-Servers>:8443` öffnen. Die Warnung zum selbstsignierten Zertifikat einmal bestätigen. Auf dem Handy muss die Spotify-App installiert sein.

Die Live-Kamera funktioniert in Browsern nur über HTTPS (oder `localhost`). Über `http://<IP>:8080` bleibt der Knopf „Code fotografieren“. Mit eigener Domain einen Reverse Proxy auf Port 8080 setzen.

### Fertiges Image verwenden

GitHub Actions baut bei jedem Push auf `main` ein Image für amd64 und arm64. Solange das Paket privat ist, ist vorher eine Anmeldung mit einem Token (Recht `read:packages`) nötig:

```bash
docker login ghcr.io
```

```bash
docker compose pull && docker compose up -d
```

## QR-Karten erzeugen

Aus einer CSV (z. B. von [Exportify](https://exportify.net)) entsteht ein farbiges A4-PDF. Benötigt [uv](https://docs.astral.sh/uv/).

```bash
uv run cards/karten.py playlist.csv -o karten.pdf
```

Doppelseitig drucken, „an langer Kante spiegeln“, Skalierung 100 %. Eine Spalte `Jahr` in der CSV überschreibt das Datum von Spotify.
