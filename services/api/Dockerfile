FROM golang:1.27-alpine3.25 AS go-build

WORKDIR /src
COPY services/api/go.mod services/api/go.sum ./services/api/
COPY services/api/ ./services/api/
WORKDIR /src/services/api
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/maktaba-api ./cmd/api

FROM rust:1-alpine AS rust-build

RUN apk add --no-cache musl-dev
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY crates/ ./crates/
COPY tools/ ./tools/
RUN cargo build --release -p tantivy-index --bin maktaba-search \
    && mkdir -p /out \
    && cp target/release/maktaba-search /out/maktaba-search

FROM alpine:3.25

RUN apk add --no-cache ca-certificates sqlite zstd \
    && addgroup -S -g 65532 app \
    && adduser -S -D -H -u 65532 -G app app \
    && mkdir -p /srv/maktaba/data /srv/maktaba/index \
    && chown -R app:app /srv/maktaba

WORKDIR /app
COPY --from=go-build /out/maktaba-api /usr/local/bin/maktaba-api
COPY --from=rust-build /out/maktaba-search /usr/local/bin/maktaba-search

ENV API_LISTEN_ADDR=:8082
ENV SQLITE3_BIN=sqlite3
ENV LOCAL_BOOKS_DIR=/srv/maktaba/data
ENV TANTIVY_SEARCH_BIN=/usr/local/bin/maktaba-search
ENV TANTIVY_INDEX_DIR=/srv/maktaba/index/passages
EXPOSE 8082
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/maktaba-api"]
