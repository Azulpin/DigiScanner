# ==================== ETAPA 1: BUILD ====================
FROM ghcr.io/cirruslabs/flutter:stable AS builder

# Fuerza la actualización del SDK a la punta de la rama stable (Dart 3.14+)
RUN git config --global --add safe.directory "$FLUTTER_ROOT" && \
    git -C "$FLUTTER_ROOT" remote set-branches origin stable && \
    git -C "$FLUTTER_ROOT" fetch --depth 1 origin stable && \
    git -C "$FLUTTER_ROOT" checkout -B stable FETCH_HEAD && \
    flutter precache --web && \
    flutter --version

WORKDIR /app

# Cacheo de dependencias antes de copiar el código fuente
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

# Copia del código y compilación web optimizada
COPY . .
RUN flutter build web --release

# ==================== ETAPA 2: RUNTIME SEGURO ====================
FROM nginxinc/nginx-unprivileged:1.27-alpine

ARG APP_VERSION=0.9.4
LABEL org.opencontainers.image.title="DigiScanner Web" \
      org.opencontainers.image.description="Aplicación web de gestión de mazos e inventario Digimon TCG" \
      org.opencontainers.image.version="${APP_VERSION}"

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/build/web /usr/share/nginx/html


USER 101

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/health || exit 1

CMD ["nginx", "-g", "daemon off;"]
CMD ["nginx", "-g", "daemon off;"]