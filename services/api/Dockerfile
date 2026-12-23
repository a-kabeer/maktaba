FROM golang:1.27-alpine3.25 AS build

WORKDIR /src
COPY services/api/go.mod services/api/go.sum ./services/api/
COPY services/api/ ./services/api/
WORKDIR /src/services/api
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/maktaba-api ./cmd/api

FROM alpine:3.25

RUN apk add --no-cache ca-certificates sqlite \
    && addgroup -S -g 65532 app \
    && adduser -S -D -H -u 65532 -G app app \
    && mkdir -p /app/data/books \
    && chown -R app:app /app

WORKDIR /app
COPY --from=build /out/maktaba-api /usr/local/bin/maktaba-api

ENV SQLITE3_BIN=sqlite3
ENV LOCAL_BOOKS_DIR=/app/data/books
EXPOSE 8082
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/maktaba-api"]
