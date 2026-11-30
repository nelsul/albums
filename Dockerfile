# Builds the Go API into one small image.
FROM golang:1.27-alpine AS api
WORKDIR /api
COPY api/go.mod api/go.sum ./
RUN go mod download
COPY api/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/albums .

FROM alpine:3.22
RUN apk add --no-cache ca-certificates tzdata && adduser -D -u 10001 app
ENV TZ=America/Sao_Paulo ADDR=:8080
COPY --from=api /out/albums /app/albums
USER app
EXPOSE 8080
CMD ["/app/albums"]
