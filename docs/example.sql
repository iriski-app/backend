-- Синтетические данные. Запускать только в отдельной БД risk_docs.
BEGIN;
DO $$ BEGIN
  IF current_database() <> 'risk_docs' OR EXISTS (SELECT 1 FROM instruments) THEN
    RAISE EXCEPTION 'Expected an empty risk_docs database';
  END IF;
END $$;

INSERT INTO instruments (id, isin, name, currency, face_value, coupon_type)
VALUES (gen_random_uuid(), 'RU000A1056U0', 'Example USD', 'USD', 1000, 'fixed'),
       (gen_random_uuid(), 'RU000A0JS3W6', 'Example RUB', 'RUB', 1000, 'fixed'),
       (gen_random_uuid(), 'RU000A105104', 'Example CNY without FX', 'CNY', 1000, 'fixed');

INSERT INTO market_data (instrument_id, trade_date, source, price_type, price_clean,
                         price_currency, accrued_int, accrued_int_currency,
                         duration_mod, convexity, loaded_at)
SELECT id, DATE '2025-12-09', 'moex', 'trade', 980, currency, 20,
       CASE WHEN currency = 'CNY' THEN 'CNY' ELSE 'RUB' END, 2, 6, now()
FROM instruments WHERE isin IN ('RU000A1056U0', 'RU000A0JS3W6', 'RU000A105104');

INSERT INTO fx_rates (currency, effective_date, source, nominal, value, loaded_at)
VALUES ('USD', '2025-12-09', 'cbr', 1, 90, now());
INSERT INTO fx_rate_observations (currency, requested_date, source, effective_date)
VALUES ('USD', '2025-12-09', 'cbr', '2025-12-09');
COMMIT;
