# syntax=docker/dockerfile:1

FROM golang:1.23-alpine AS builder
RUN apk add --no-cache git
RUN CGO_ENABLED=0 go install -ldflags="-s -w" github.com/pufferffish/wireproxy/cmd/wireproxy@v1.0.9

FROM alpine:3.21
RUN apk add --no-cache curl jq wireguard-tools-wg ca-certificates tzdata \
    && addgroup -S warp && adduser -S -G warp warp \
    && mkdir -p /data && chown -R warp:warp /data

COPY --from=builder /go/bin/wireproxy /usr/local/bin/wireproxy
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

USER warp
WORKDIR /data

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD nc -z 127.0.0.1 "${SOCKS_PORT:-1080}" || exit 1

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
