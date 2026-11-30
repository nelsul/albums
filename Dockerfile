# The Go API, with the media worker's tools: libvips (HEIC through libheif), ffmpeg and exiftool (GPS).
# Debian 13: libheif 1.19+ reads the HEIC layout of recent iPhones (HDR gain maps), as in curitiba-trip.

FROM golang:1.27-trixie AS build
WORKDIR /api
COPY api/go.mod api/go.sum ./
RUN go mod download
COPY api/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/albums .

# The real processor's test, run against sample files (not used in production):
#   docker build --target media-test -t albums-media-test .
#   docker run --rm -v /path/to/samples:/samples:ro albums-media-test
FROM golang:1.27-trixie AS media-test
RUN apt-get update \
 && apt-get install -y --no-install-recommends libvips-tools libheif-plugin-libde265 ffmpeg libimage-exiftool-perl \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /api
COPY api/go.mod api/go.sum ./
RUN go mod download
COPY api/ ./
ENV TEST_MEDIA_DIR=/samples
CMD ["go", "test", "-count=1", "-run", "TestToolProcessor", "-v", "./..."]

FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends libvips-tools libheif-plugin-libde265 ffmpeg libimage-exiftool-perl ca-certificates tzdata \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --uid 10001 --create-home app
ENV TZ=America/Sao_Paulo ADDR=:8080
COPY --from=build /out/albums /app/albums
USER app
EXPOSE 8080
CMD ["/app/albums"]
