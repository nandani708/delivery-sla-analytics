-- =====================================================================
-- 02_sla_breach.sql
-- Goal: measure delivery-promise (SLA) breaches and find their root cause.
-- SLA breach = delivered after the promised (estimated) delivery date.
-- =====================================================================

-- name: sla_headline
SELECT COUNT(*)                                                   AS orders,
       ROUND(100.0 * AVG(is_late::INT), 2)                        AS sla_breach_pct,
       ROUND(AVG(delivery_days), 1)                               AS avg_delivery_days,
       ROUND(MEDIAN(delivery_days), 1)                            AS median_delivery_days,
       ROUND(AVG(days_vs_promise) FILTER (WHERE is_late), 1)      AS avg_days_late_when_late,
       ROUND(AVG(-days_vs_promise) FILTER (WHERE NOT is_late), 1) AS avg_days_early_when_on_time
FROM orders_clean;

-- name: sla_monthly_trend
-- Monthly breach rate (months with < 500 orders excluded as noise)
SELECT order_month::DATE                          AS month,
       COUNT(*)                                   AS orders,
       ROUND(100.0 * AVG(is_late::INT), 2)        AS sla_breach_pct,
       ROUND(AVG(delivery_days), 1)               AS avg_delivery_days
FROM orders_clean
GROUP BY order_month
HAVING COUNT(*) >= 500
ORDER BY month;

-- name: sla_by_state
-- Which destination states break the promise most? (min 500 orders)
WITH state_stats AS (
    SELECT customer_state,
           COUNT(*)                            AS orders,
           ROUND(100.0 * AVG(is_late::INT), 2) AS sla_breach_pct,
           ROUND(AVG(delivery_days), 1)        AS avg_delivery_days
    FROM orders_clean
    GROUP BY customer_state
    HAVING COUNT(*) >= 500
)
SELECT *,
       RANK() OVER (ORDER BY sla_breach_pct DESC) AS breach_rank,
       ROUND(sla_breach_pct - (SELECT 100.0 * AVG(is_late::INT) FROM orders_clean), 2)
                                                   AS pts_vs_national
FROM state_stats
ORDER BY sla_breach_pct DESC;

-- name: sla_root_cause
-- Split late orders by WHERE the delay entered the chain:
--   seller handed over after its shipping deadline  -> seller-caused
--   seller on time, but still late                  -> carrier / last-mile caused
WITH late AS (
    SELECT CASE WHEN seller_missed_ship_deadline THEN 'Seller missed ship deadline'
                ELSE 'Seller on time -> carrier transit delay' END AS root_cause,
           seller_dispatch_days, carrier_transit_days, days_vs_promise
    FROM orders_clean
    WHERE is_late
)
SELECT root_cause,
       COUNT(*)                                            AS late_orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct_of_late_orders,
       ROUND(AVG(seller_dispatch_days), 1)                 AS avg_seller_dispatch_days,
       ROUND(AVG(carrier_transit_days), 1)                 AS avg_carrier_transit_days,
       ROUND(AVG(days_vs_promise), 1)                      AS avg_days_late
FROM late
GROUP BY root_cause
ORDER BY late_orders DESC;

-- name: breach_rate_by_seller_handover
-- How much does a late seller handover raise the chance of breaking the promise?
SELECT CASE WHEN seller_missed_ship_deadline THEN 'Seller late to hand over'
            ELSE 'Seller on time' END             AS seller_handover,
       COUNT(*)                                   AS orders,
       ROUND(100.0 * AVG(is_late::INT), 2)        AS sla_breach_pct
FROM orders_clean
GROUP BY 1
ORDER BY 1;

-- name: stage_durations_late_vs_ontime
-- Where does the time go? Compare each stage for late vs on-time orders.
SELECT CASE WHEN is_late THEN 'Late' ELSE 'On time' END       AS outcome,
       ROUND(AVG(DATE_DIFF('hour', purchased_at, approved_at) / 24.0), 2) AS approval_days,
       ROUND(AVG(seller_dispatch_days), 2)                    AS seller_dispatch_days,
       ROUND(AVG(carrier_transit_days), 2)                    AS carrier_transit_days,
       ROUND(AVG(delivery_days), 2)                           AS total_days
FROM orders_clean
GROUP BY 1;
