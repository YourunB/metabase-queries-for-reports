WITH
  params AS (
    SELECT
      DATE_TRUNC('second', {{start_date}}::timestamp) AS start_date,
      DATE_TRUNC('second', {{end_date}}::timestamp) + INTERVAL '1 day' AS end_date
  ),

  -- Собираем текстовые overrides
  overrides_txt AS (
    SELECT NULL::text AS override_start_txt, NULL::text AS override_end_txt
    [[ UNION ALL
      SELECT
        {{compare_start_date}}::text AS override_start_txt,
        {{compare_end_date}}::text AS override_end_txt
    ]]
  ),

  overrides_agg AS (
    SELECT
      MAX(NULLIF(override_start_txt, '')) AS override_start_txt,
      MAX(NULLIF(override_end_txt,   '')) AS override_end_txt
    FROM overrides_txt
  ),

  overrides_parsed AS (
    SELECT
      CASE WHEN override_start_txt IS NULL THEN NULL
           ELSE DATE_TRUNC('second', override_start_txt::timestamp)
      END AS override_start,
      CASE WHEN override_end_txt IS NULL THEN NULL
           ELSE DATE_TRUNC('second', override_end_txt::timestamp) + INTERVAL '1 day'
      END AS override_end
    FROM overrides_agg
  ),

  intervals AS (
    SELECT
      p.start_date,
      p.end_date,
      (p.end_date - p.start_date) AS period_length,

      -- prev_start_date
      COALESCE(
        o.override_start,
        CASE
          WHEN (p.end_date - p.start_date) < INTERVAL '1 month'
            THEN (p.start_date - INTERVAL '1 month')
          ELSE (p.start_date - (p.end_date - p.start_date))
        END
      ) AS prev_start_date,

      -- prev_end_date
      COALESCE(
        o.override_end,
        CASE
          WHEN (p.end_date - p.start_date) < INTERVAL '1 month'
            THEN (p.end_date - INTERVAL '1 month')
          ELSE p.start_date
        END
      ) AS prev_end_date
    FROM params p
    CROSS JOIN overrides_parsed o
  ),

  current_clients AS (
    SELECT
      s.id_user,
      MAX(s.phone) AS phone,
      i.end_date AS period_date
    FROM {{#482-sessions-clients-en}} s
    JOIN intervals i ON TRUE
    WHERE s.id_club = {{id_club}}::int
      AND s.fact_s_local >= i.start_date AND s.fact_s_local < i.end_date
      --AND s.fact_e_local >= i.start_date AND s.fact_e_local < i.end_date
    GROUP BY s.id_user, i.end_date
  ),

  past_tx_current AS (
    SELECT DISTINCT s.id_user
    FROM {{#482-sessions-clients-en}} s
    JOIN intervals i ON TRUE
    WHERE s.id_club = {{id_club}}::int
      AND s.fact_s_local < i.start_date
  ),

  classified_current AS (
    SELECT
      cc.period_date,
      cc.id_user,
      CASE
        WHEN cc.phone IS NULL THEN 'одноразовый'
        WHEN pt.id_user IS NOT NULL THEN 'повторный'
        ELSE 'новый'
      END AS client_type
    FROM current_clients cc
    LEFT JOIN past_tx_current pt ON cc.id_user = pt.id_user
  ),

  prev_clients AS (
    SELECT
      s.id_user,
      MAX(s.phone) AS phone,
      i.prev_end_date AS period_date
    FROM {{#482-sessions-clients-en}} s
    JOIN intervals i ON TRUE
    WHERE s.id_club = {{id_club}}::int
      AND s.fact_s_local >= i.prev_start_date AND s.fact_s_local < i.prev_end_date
      --AND s.fact_e_local >= i.prev_start_date AND s.fact_e_local < i.prev_end_date
    GROUP BY s.id_user, i.prev_end_date
  ),

  past_tx_prev AS (
    SELECT DISTINCT s.id_user
    FROM {{#482-sessions-clients-en}} s
    JOIN intervals i ON TRUE
    WHERE s.id_club = {{id_club}}::int
      AND s.fact_s_local < i.prev_start_date
  ),

  classified_prev AS (
    SELECT
      pc.period_date,
      pc.id_user,
      CASE
        WHEN pc.phone IS NULL THEN 'одноразовый'
        WHEN pt.id_user IS NOT NULL THEN 'повторный'
        ELSE 'новый'
      END AS client_type
    FROM prev_clients pc
    LEFT JOIN past_tx_prev pt ON pc.id_user = pt.id_user
  ),

  all_classified AS (
    SELECT * FROM classified_current
    UNION ALL
    SELECT * FROM classified_prev
  )

-- Финальный вывод: каждый тип клиента в отдельной колонке + всего
SELECT
  period_date,
  COUNT(DISTINCT id_user) FILTER (WHERE client_type = 'новый') AS new_clients,
  COUNT(DISTINCT id_user) FILTER (WHERE client_type = 'повторный') AS repeat_clients,
  COUNT(DISTINCT id_user) FILTER (WHERE client_type = 'одноразовый') AS one_time_clients,
  COUNT(DISTINCT id_user) AS total_clients
FROM all_classified
GROUP BY period_date
ORDER BY period_date;
