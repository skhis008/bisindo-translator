# Root Dockerfile (untuk Hugging Face Spaces / platform yang build dari root repo)
# Backend Go BISINDO API
FROM golang:1.25-alpine AS builder

RUN apk add --no-cache git ca-certificates tzdata
WORKDIR /app

COPY backend_go/go.mod backend_go/go.sum ./
RUN go mod download

COPY backend_go/ ./

RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build \
    -ldflags="-s -w" \
    -o /app/bin/bisindo-api \
    ./cmd/api

FROM alpine:3.20
RUN apk --no-cache add ca-certificates tzdata wget
RUN addgroup -S appgroup && adduser -S appuser -G appgroup
WORKDIR /app
COPY --from=builder /app/bin/bisindo-api .
RUN chown -R appuser:appgroup /app
USER appuser

ENV PORT=7860
EXPOSE 7860

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget --no-verbose --tries=1 --spider http://localhost:${PORT}/health || exit 1

CMD ["./bisindo-api"]
