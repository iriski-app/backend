FROM golang:1.26.1

WORKDIR /app

COPY go.mod go.sum ./
RUN go mod download

COPY . .

RUN go build -o /app/bin/api ./cmd/api \
    && go build -o /app/bin/collector ./cmd/collector \
    && go build -o /app/bin/fx-collector ./cmd/fx-collector \
    && go build -o /app/bin/scheduler ./cmd/scheduler \
    && sed -i 's/\r$//' /app/scripts/update-market-data.sh \
    && chmod +x /app/scripts/update-market-data.sh

EXPOSE 8000

CMD ["/app/bin/api"]
