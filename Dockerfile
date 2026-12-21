FROM --platform=$BUILDPLATFORM node:24-alpine AS deps
WORKDIR /deps
RUN npm install --no-save --ignore-scripts jsqr@1.4.0

FROM nginx:alpine
LABEL org.opencontainers.image.description="QR-Code-Scanner für Spotify-Lieder"
RUN apk add --no-cache openssl
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --chmod=755 cert.sh /docker-entrypoint.d/40-cert.sh
COPY web/ /usr/share/nginx/html/
COPY --from=deps /deps/node_modules/jsqr/dist/jsQR.js /usr/share/nginx/html/jsQR.js
HEALTHCHECK CMD wget -q -O /dev/null http://127.0.0.1/ || exit 1
