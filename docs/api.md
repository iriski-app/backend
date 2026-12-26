# HTTP API

[Первый запуск](../README.md) · [Как проверить число](calculation.md) · [Диагностика в БД](data.md)

Выполняйте блоки по порядку в одном окне PowerShell 7 после загрузки `example.sql`. В ответах ниже оставлены поля, по которым удобно сверить результат. Сервер генерирует новые UUID при каждом запуске расчёта.

## 1. Проверить API и найти бумагу

```powershell
$api = 'http://127.0.0.1:18000/api/v1'
$calc = "$api/risk-calculations"
Invoke-RestMethod "$api/healthz"
Invoke-RestMethod "$api/instruments/RU000A1056U0?source=moex"
```

`GET /healthz` возвращает HTTP 200 и `{"status":"ok"}`. Проверка охватывает сам HTTP-обработчик. Доступность котировок проверяет второй запрос, `GET /instruments/{isin}`. Параметр `source` по умолчанию равен `moex`.

```json
{
  "isin": "RU000A1056U0",
  "price_clean": 980, "price_currency": "USD",
  "accrued_int": 20, "accrued_int_currency": "RUB",
  "duration_mod": 2, "convexity": 6,
  "ready_for_calculation": true, "calculation_status": "ready"
}
```

При `estimate_possible` сервер может запросить оценку пропущенной метрики. При `unavailable` проверьте `missing_parameters`. Дата в карточке относится к одной бумаге. Для корзины сервер подберёт общую дату.

## 2. Создать расчёт и сохранить сессию

`POST /risk-calculations` принимает непустой массив `positions`. У каждой позиции есть ISIN, направление `buy` или `sell` и целое положительное количество **бумаг**.

```powershell
$body = '{"positions":[{"isin":"RU000A1056U0","side":"buy","quantity":10}],"incomplete":false}'
$result = Invoke-RestMethod $calc -Method Post -ContentType application/json -Body $body -SessionVariable iris
$id = $result.id
$result | ConvertTo-Json -Depth 5
```

Ответ HTTP 201 содержит расчёт. `market_value` и `dv01` выражены в рублях. Сумма вкладов относится к росту доходности на 1 б. п.

```json
{
  "status": "success", "as_of_date": "2025-12-09T00:00:00Z",
  "total_dv01_rub": -176.413534, "incomplete": false,
  "positions": [{
    "side": "buy", "quantity": 10, "market_value": 882200,
    "currency": "RUB", "price_fx_rate": 90, "accrued_int_fx_rate": 1,
    "duration_mod": 2, "dv01": -176.413534
  }]
}
```

`-SessionVariable iris` сохраняет cookie `session_id` на стороне клиента. Для последующих запросов нужны и эта cookie, и верхнеуровневый `id` расчёта. У отдельных позиций свои идентификаторы. В браузере при запросах между разными источниками передавайте `credentials: 'include'`.

## 3. Прочитать результат и изменить доходность

```powershell
Invoke-RestMethod "$calc/$id" -WebSession $iris
Invoke-RestMethod "$calc/$id/stress-scenarios" -Method Post -WebSession $iris -ContentType application/json -Body '{"shift_bp":100,"include_ml_analysis":false}'
```

`GET /risk-calculations/{id}` возвращает HTTP 200 с сохранённым расчётом. Проверьте совпадение `id` и `total_dv01_rub` с шагом 2.

`POST /risk-calculations/{id}/stress-scenarios` принимает числовой `shift_bp` от −200 до +200 включительно. Флаг `include_ml_analysis: true` включает проверку применимости экспериментальной модели. Для долларовой цены из примера модель неприменима. При подключённом клиенте ML сервер вернёт `outside_model_range` в `ml_analysis.reason`. Аналитический расчёт останется доступен.

В запросе выше дополнительный анализ отключён. Ответ при +100 б. п. (HTTP 200) содержит следующие поля.

```json
{
  "shift_bp": 100, "currency": "RUB", "approximate": true,
  "total_change_rub": -17379.34, "ml_analysis": {"status":"not_requested"}
}
```

## 4. Получить объяснение

```powershell
Invoke-RestMethod "$calc/$id/explanations" -Method Post -WebSession $iris -SkipHttpErrorCheck
```

`POST /risk-calculations/{id}/explanations` использует сохранённый DV01. Тело запроса не требуется. При успехе сервер возвращает HTTP 201 с `text`, `validation_ok`, `sources` и `model_version`. Для проверки успешного ответа подключите ML-сервис с настроенным LLM-провайдером и перезапустите API.

При отключённом сервисе ожидается HTTP 503. Исходный расчёт по-прежнему доступен по GET.

```json
{"code":"explanation_unavailable","message":"Не удалось получить объяснение","details":null}
```

## 5. Проверить отказ и частичный итог

В тестовой базе намеренно нет курса CNY. Сначала отправьте обе позиции, затем повторите запрос только с доступной бумагой.

```powershell
$both = '{"positions":[{"isin":"RU000A1056U0","side":"buy","quantity":10},{"isin":"RU000A105104","side":"sell","quantity":1}]}'
Invoke-RestMethod $calc -Method Post -ContentType application/json -Body $both -WebSession $iris -SkipHttpErrorCheck
$part = $body.Replace('false','true')
Invoke-RestMethod $calc -Method Post -ContentType application/json -Body $part -WebSession $iris
```

Первый запрос завершится HTTP 422 с `code=missing_fx_rate`. В `details` будут `isin=RU000A105104`, `currency=CNY` и `field=price_clean`. Если нужна оценка всей корзины, на этом остановитесь.

Во втором запросе клиент явно исключил позицию в CNY. Ответ HTTP 201 содержит `incomplete=true` и `total_dv01_rub=-176.413534`. Флаг фиксирует решение клиента. Сам сервер проверяет все присланные позиции и прерывает расчёт при ошибке.

| HTTP | Код | Что проверить |
|---|---|---|
| 400 | `invalid_isin` | Формат и контрольную сумму ISIN |
| 404 | `instrument_not_found` | Есть ли выпуск в `instruments` |
| 404 | `calculation_not_found` | UUID расчёта и cookie исходной сессии |
| 422 | `invalid_shift` | Единицы и границы сдвига |
| 422 | `ml_unsupported_input` | Допуск выпуска к модели |
| 502 | `explanation_unverified` | Ответ не прошёл проверку |
| 503 | `ml_unavailable` | Доступность модели восстановления |
| 504 | `calculation_timeout` | Время обработки корзины |

[Маршруты](../internal/api/router.go) · [Поля ответа](../internal/api/dto.go) · [Обработчик расчёта](../internal/api/calculations.go)
