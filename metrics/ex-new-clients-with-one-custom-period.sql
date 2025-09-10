WITH
  params AS (
    SELECT
      {{period_start}}::date AS period_date
  ),
  overrides_txt AS (
    SELECT
      NULL::TEXT AS override_date_txt [[ UNION ALL
      SELECT {{compare_date}}::text AS override_date_txt
    ]]
  ),
  overrides_agg AS (
    SELECT
      MAX(NULLIF(override_date_txt, '')) AS override_date_txt
    FROM
      overrides_txt
  ),
  overrides_parsed AS (
    SELECT
      CASE
        WHEN override_date_txt IS NULL THEN NULL
        ELSE DATE_TRUNC('day', override_date_txt::timestamp)::date
      END AS override_date
    FROM
      overrides_agg
  ),
  dates AS (
    SELECT
      p.period_date,
      COALESCE(
        o.override_date,
        (p.period_date - INTERVAL '1 month')::date
      ) AS prev_date
    FROM
      params p
      CROSS JOIN overrides_parsed o
  ),
  -- Платежи в текущий день
  current_day_payments AS (
    SELECT DISTINCT
      p.id_user
    FROM
      {{#159-platezhi-ru}} p
      JOIN dates d ON p.payment_time_local::date = d.period_date
    WHERE
      p.id_club = {{id_club}}::int
      AND p.id_payment_type IS NOT NULL
  ),
  -- Платежи до текущего дня
  past_payments AS (
    SELECT DISTINCT
      p.id_user
    FROM
      {{#159-platezhi-ru}} p
      JOIN dates d ON p.payment_time_local::date < d.period_date
    WHERE
      p.id_club = {{id_club}}::int
      AND p.id_payment_type IS NOT NULL
  ),
  -- Платежи в предыдущий день
  prev_day_payments AS (
    SELECT DISTINCT
      p.id_user
    FROM
      {{#159-platezhi-ru}} p
      JOIN dates d ON p.payment_time_local::date = d.prev_date
    WHERE
      p.id_club = {{id_club}}::int
      AND p.id_payment_type IS NOT NULL
  ),
  -- Платежи до предыдущего дня
  past_before_prev_payments AS (
    SELECT DISTINCT
      p.id_user
    FROM
      {{#159-platezhi-ru}} p
      JOIN dates d ON p.payment_time_local::date < d.prev_date
    WHERE
      p.id_club = {{id_club}}::int
      AND p.id_payment_type IS NOT NULL
  ),
  -- Все клиенты с телефоном
  clients_with_phone AS (
    SELECT DISTINCT
      id_user
    FROM
      {{#185-klienty-ru}}
    WHERE
      id_club = {{id_club}}::int
      AND phone IS NOT NULL
  ),
  -- Новые клиенты в текущий день
  new_clients AS (
    SELECT
      cp.id_user
    FROM
      current_day_payments cp
      LEFT JOIN past_payments pp ON cp.id_user = pp.id_user
      JOIN clients_with_phone cwp ON cp.id_user = cwp.id_user
    WHERE
      pp.id_user IS NULL
  ),
  -- Новые клиенты в предыдущий день
  prev_new_clients AS (
    SELECT
      cp.id_user
    FROM
      prev_day_payments cp
      LEFT JOIN past_before_prev_payments pp ON cp.id_user = pp.id_user
      JOIN clients_with_phone cwp ON cp.id_user = cwp.id_user
    WHERE
      pp.id_user IS NULL
  )
  -- Финальный вывод
SELECT
  COUNT(DISTINCT id_user) AS new_clients,
  d.period_date AS period_date
FROM
  new_clients,
  dates d
GROUP BY
  d.period_date
UNION ALL
SELECT
  COUNT(DISTINCT id_user) AS new_clients,
  d.prev_date AS period_date
FROM
  prev_new_clients,
  dates d
GROUP BY
  d.prev_date
ORDER BY
  period_date;