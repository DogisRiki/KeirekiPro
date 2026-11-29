FROM golang:1.27-trixie AS builder
RUN echo build

FROM debian:trixie-slim
COPY --from=builder /app /app
