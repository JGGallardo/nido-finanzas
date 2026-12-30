FROM debian:bookworm-slim AS web-build
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils libglu1-mesa nodejs && rm -rf /var/lib/apt/lists/*
ARG FLUTTER_VERSION=3.47.6
ARG FLUTTER_ARCHIVE_SHA256=f1631b9c2c8b3529323db412b0d1beacf4a748f8783b0d7cf599a8fd5f461675
RUN curl --retry 3 -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" -o /tmp/flutter.tar.xz \
    && printf '%s  %s\n' "${FLUTTER_ARCHIVE_SHA256}" /tmp/flutter.tar.xz | sha256sum -c - \
    && tar -xJf /tmp/flutter.tar.xz -C /opt && rm /tmp/flutter.tar.xz
ENV PATH="/opt/flutter/bin:${PATH}"
RUN git config --system --add safe.directory /opt/flutter && flutter --disable-analytics && flutter config --enable-web
WORKDIR /src
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY lib ./lib
COPY web ./web
COPY tool ./tool
ARG API_BASE_URL=
RUN flutter build web --release --base-href /nido-finanzas/ --no-web-resources-cdn --dart-define=API_BASE_URL=${API_BASE_URL} && node tool/generate_sw.mjs

FROM node:22-bookworm-slim AS runtime
ENV NODE_ENV=production WEB_DIRECTORY=/app/web
WORKDIR /app/backend
COPY backend/package*.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY backend/src ./src
COPY backend/migrations ./migrations
COPY --from=web-build /src/build/web /app/web
USER node
CMD ["node", "src/server.js"]
