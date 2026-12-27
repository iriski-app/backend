# Рыночные данные и диагностика

[Первый запуск](../README.md) · [HTTP API](api.md) · [Методика](calculation.md)

## Загрузить один торговый день

Используйте контейнер из README и отдельное окно PowerShell из корня `backend`. Для рыночных данных создайте базу `risk_market` один раз.

```powershell
docker exec iriski-docs-db createdb -U postgres risk_market
$env:DB_HOST = '127.0.0.1'
$env:DB_PORT = '55432'
$env:DB_USER = 'postgres'
$env:DB_PASSWORD = 'docs_local'
$env:POSTGRES_DB = 'risk_market'
$day = '2025-12-09'
go run ./cmd/fx-collector --date $day
go run ./cmd/collector --date $day
```

[Первый процесс](../cmd/fx-collector/main.go) сохраняет курсы ЦБ. [Второй](../cmd/collector/main.go) загружает бумаги и котировки MOEX. Каждый обрабатывает одну дату и завершается. В этой ветке нет встроенного расписания. При повторном запуске для той же даты используйте только две последние команды в настроенном окне.

Чтобы проверить реальные данные параллельно с учебным примером, запустите в этом окне `$env:HTTP_ADDR = '127.0.0.1:18001'` и `go run ./cmd/api`. В [примерах запросов](api.md) замените порт на 18001 и выберите ISIN из новой базы.

## Что попадает в базу

[Сборщик](../internal/collector/service.go) запрашивает справочник и историю режимов TQOB, TQCB и TQOY. Он обрабатывает государственные, корпоративные и юаневые выпуски в пределах [правил отбора](../internal/collector/normalize.go).

- Нужны идентификаторы и название, фиксированный тип номинала и поддерживаемый тип облигации. Например, выпуск с типом «Амортизируемая облигация» не пройдёт отбор, даже если биржа находит его по ISIN.
- Допускаются совпадающие валюты номинала и расчётов RUB/RUB и CNY/CNY. На TQCB также поддерживаются USD/RUB и EUR/RUB. Код SUR приводится к RUB.
- Снимок требует положительного числа сделок. Отсутствие котировки на конкретную дату и отсутствие выпуска в справочнике проверяются отдельно.
- Для графиков выплат по умолчанию работают пять обработчиков. `COLLECTOR_WORKERS` принимает целое число от 1 до 100. Проверить график одного выпуска можно командой `go run ./cmd/bondization --secid <SECID>`, подставив биржевой код.

У ЦБ в логе `FX rates saved` указаны запрошенная дата, дата действия и число курсов. У MOEX проверьте `run_id`, статус и счётчики в `etl_runs`. При `partial_success` часть данных сохранилась. Посмотрите `error` и проверьте нужный выпуск отдельно. При `failed` проверьте причину перед повторным запуском.

Ошибка `TLS handshake timeout` означает, что соединение не удалось установить за отведённое время. Проверьте доступность `iss.moex.com` и прокси из среды запуска. При `x509: certificate signed by unknown authority` проверьте доверенные корневые сертификаты. Для Linux-контейнера каталог с доверенным корневым сертификатом можно подключить только для чтения и указать через `SSL_CERT_DIR`. На Windows проверьте системное хранилище сертификатов.

## Как связаны записи

```mermaid
erDiagram
    instruments ||--o{ market_data : instrument_id
    market_data ||--o| bond_features : snapshot
    fx_rate_observations }o--|| fx_rates : effective_date
    baskets ||--o{ basket_items : basket_id
    instruments ||--o{ basket_items : instrument_id
    calc_runs ||--o{ calc_results : calc_run_id
    instruments ||--o{ calc_results : instrument_id
    calc_runs ||--o{ llm_explanations : calc_run_id
```

Схема показывает связи для поиска и расчёта. Полный состав таблиц задают [модели](../internal/storage/models) и [миграция](../internal/storage/postgres/db.go). HTTP-запрос передаёт позиции напрямую. Расчёт связан с сессией через `calc_runs.session_id`. В `calc_results` копируются использованные значения, включая курсы и оценки. Поэтому старый результат можно проверить после обновления котировок.

| Поле | Что оно датирует |
|---|---|
| `market_data.trade_date` | Торговый день снимка. Вместе с `instrument_id` и `source` определяет запись |
| `loaded_at` | Момент загрузки записи на сервер |
| `calc_runs.as_of_date` | Последний общий торговый день всех переданных бумаг, максимум вчера по Москве |
| `calc_results.market_date` | Снимок, использованный для конкретной позиции |
| `fx_rate_observations.requested_date` | День, на который запрошен курс |
| `fx_rates.effective_date` | День начала действия курса по ответу ЦБ |

Если одна бумага торговалась в понедельник и пятницу, а вторая только в пятницу, [запрос общей даты](../internal/storage/postgres/market_data.go) выберет пятницу. Наличие снимка ещё не гарантирует полноту его полей. Для валютной позиции [поиск курса](../internal/storage/postgres/fx_rates.go) требует подтверждения именно на пятницу. Дата начала действия курса может быть более ранней.

## SQL для проверки

Откройте psql. Для тестовых данных из README замените `risk_market` на `risk_docs`. В учебной базе журнал загрузок пуст, поскольку строки добавлены напрямую. Для выхода введите `\q`.

```powershell
docker exec -it iriski-docs-db psql -U postgres -d risk_market
```

**Последние запуски и доступные ISIN**

```sql
SELECT trade_date, status, rows_loaded, rows_rejected, error
FROM etl_runs ORDER BY started_at DESC LIMIT 5;

SELECT isin, name, currency FROM instruments ORDER BY isin LIMIT 20;
```

**Бумага и её последний снимок.** Если запрос вернул строку с пустой датой, инструмент есть, но снимок MOEX отсутствует.

```sql
SELECT i.isin, i.name, m.trade_date, m.loaded_at, m.price_clean,
       m.price_currency, m.accrued_int, m.accrued_int_currency,
       m.duration_mod, m.convexity
FROM instruments i
LEFT JOIN market_data m ON m.instrument_id = i.id AND m.source = 'moex'
WHERE i.isin = 'RU000A1056U0'
ORDER BY m.trade_date DESC LIMIT 1;
```

**Курс на дату оценки.** Для контрольного примера ожидается 90 ₽ за доллар.

```sql
SELECT o.requested_date, r.effective_date, r.currency, r.value / r.nominal AS rub_per_unit
FROM fx_rate_observations o
JOIN fx_rates r USING (currency, effective_date, source)
WHERE o.source = 'cbr' AND o.currency = 'USD' AND o.requested_date = '2025-12-09';
```

**Сохранённые позиции.** После приглашения вставьте UUID из `$result.id` без кавычек.

```sql
\prompt 'Calculation UUID: ' run_id
SELECT r.as_of_date, r.incomplete, r.total_dv01_rub, p.isin, p.market_date,
       p.side, p.quantity, p.price_clean, p.price_fx_rate, p.accrued_int,
       p.accrued_int_fx_rate, p.fair_value, p.duration_mod, p.convexity, p.dv01
FROM calc_runs r JOIN calc_results p ON p.calc_run_id = r.id
WHERE r.id = :'run_id';
```
