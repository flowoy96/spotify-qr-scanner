#!/bin/sh
# Selbstsigniertes Zertifikat beim ersten Start, damit die Kamera per HTTPS funktioniert.
set -e
[ -f /certs/cert.pem ] && [ -f /certs/key.pem ] && exit 0
mkdir -p /certs
openssl req -x509 -newkey rsa:2048 -nodes -days 825 \
  -keyout /certs/key.pem -out /certs/cert.pem \
  -subj "/CN=qr-scanner" -addext "subjectAltName=DNS:localhost,DNS:qr-scanner"
