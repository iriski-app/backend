# ИрискИ · API расчёта процентного риска

Сколько потеряет позиция при росте доходности на один базисный пункт? Для покупки десяти облигаций стоимостью 882 200 ₽ из [контрольного примера](docs/calculation.md) ответ составит **−176,41 ₽**. Для продажи тех же бумаг знак изменится. API возвращает вклад каждой сделки и общий DV01 корзины в рублях.

[HTTP API](docs/api.md) · [Формулы и валюты](docs/calculation.md) · [Загрузка данных и SQL](docs/data.md)

```mermaid
flowchart LR
    MOEX --> Collector[collector]
    CBR[Банк России] --> FX[fx-collector]
    Collector --> DB[(PostgreSQL)]
    FX --> DB
    UI[Frontend] -->|HTTP| API[Go API]
    API <--> DB
    API --> Risk[internal/risk]
    API -. gRPC .-> ML[ML-сервис]
```

Сборщики заранее сохраняют котировки и курсы. При расчёте Go читает их из PostgreSQL. Если дюрация и выпуклость известны, для DV01 достаточно API и базы.

## Первый запуск

Понадобятся Go 1.26.1, Docker и PowerShell 7. Команды рассчитаны на запуск из корня репозитория `backend`. В примере PostgreSQL 17 работает в отдельном контейнере, API запускается на хосте. Порты 55432 и 18000 выбраны для локальной проверки.

**Первый терминал.** Запустите пустую базу и дождитесь сообщения `accepting connections`. Если PostgreSQL ещё запускается, повторите вторую команду.

```powershell
docker run --rm -d --name iriski-docs-db -p 127.0.0.1:55432:5432 -e POSTGRES_PASSWORD=docs_local -e POSTGRES_DB=risk_docs postgres:17-alpine
docker exec iriski-docs-db pg_isready -U postgres -d risk_docs
```

Задайте параметры в том же окне и запустите сервер.

```powershell
$env:DB_HOST = '127.0.0.1'
$env:DB_PORT = '55432'
$env:DB_USER = 'postgres'
$env:DB_PASSWORD = 'docs_local'
$env:POSTGRES_DB = 'risk_docs'
$env:HTTP_ADDR = '127.0.0.1:18000'
go run ./cmd/api
```

При старте [API](cmd/api/main.go) вызывает [CreateTables](internal/storage/postgres/db.go). GORM создаёт таблицы и обновляет схему в транзакции. База должна существовать, а пользователю нужны права на изменение схемы. Сборщики используют тот же механизм. Блокировка PostgreSQL защищает от одновременного выполнения миграций.

**Второй терминал.** Проверьте ответ `{"status":"ok"}` и загрузите [три тестовые бумаги](docs/example.sql). Скрипт выполняется только в `risk_docs` с пустой таблицей инструментов. ISIN настоящие, все финансовые параметры условные.

```powershell
Invoke-RestMethod http://127.0.0.1:18000/api/v1/healthz
Get-Content docs/example.sql -Raw | docker exec -i iriski-docs-db psql -v ON_ERROR_STOP=1 -U postgres -d risk_docs
```

Теперь [рассчитайте сделку и запустите стресс-сценарий](docs/api.md). Для работы с биржевыми данными предусмотрен [отдельный пример](docs/data.md) с базой `risk_market`.

## Конфигурация

[Настройки PostgreSQL](internal/storage/postgres/config.go) читаются из окружения и локального `.env`. Значения из окружения имеют приоритет.

| Переменная | Если не задана | Назначение |
|---|---|---|
| `DB_HOST`, `DB_PORT` | `localhost`, `5432` | Адрес PostgreSQL |
| `DB_USER`, `DB_PASSWORD` | `postgres`, `postgres` | Локальная учётная запись |
| `POSTGRES_DB` | `risk_metrics` | Имя базы |
| `HTTP_ADDR` | `:8000` | Адрес HTTP-сервера |
| `ML_GRPC_ADDRESS` | Клиент отключён | Адрес ML-сервиса в формате `host:port` |
| `MOEX_BASE_URL`, `CBR_BASE_URL` | Адреса из [клиента MOEX](internal/clients/moex/client.go) и [клиента ЦБ](internal/clients/cbr/client.go) | Переопределение источников |
| `COLLECTOR_WORKERS` | `5` | Число параллельных обработчиков выпуклости |

Для прямых запросов из браузера [CORS](internal/api/router.go) разрешает `http://localhost:3000` с cookie. При запуске через Docker адреса сервисов внутри сети Compose могут отличаться от адресов на хосте.

## Тесты и линтер

Выполните во втором терминале. Без `TEST_DATABASE_DSN` тесты, которым нужен PostgreSQL, будут пропущены. В CI используется golangci-lint v2.13.

```powershell
$env:TEST_DATABASE_DSN = 'host=127.0.0.1 port=55432 user=postgres password=docs_local dbname=risk_docs sslmode=disable'
go test -count=1 ./...
golangci-lint run
```

После проверки остановите API сочетанием Ctrl+C. Команда `docker stop iriski-docs-db` удалит временный контейнер вместе с обеими тестовыми базами, поскольку он запущен с `--rm`.
