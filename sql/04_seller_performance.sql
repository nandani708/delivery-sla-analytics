-- =====================================================================
-- 04_seller_performance.sql
-- Goal: seller scorecards, decile ranking within region, concentration
-- of failures, and rolling / week-over-week operating trends.
-- Window functions used: NTILE, RANK, PERCENT_RANK, LAG, rolling AVG.
-- =====================================================================

-- Seller-level scorecard (sellers with 30+ delivered orders)
CREATE OR REPLACE TABLE seller_scorecard AS
SELECT os.seller_id,
       os.seller_state,
       COUNT(*)                                                         AS orders,
       ROUND(SUM(os.seller_item_value), 0)                              AS gmv,
       ROUND(100.0 * AVG(oc.is_late::INT), 2)                           AS sla_breach_pct,
       ROUND(100.0 * AVG((oc.carrier_pickup_at > os.seller_ship_deadline)::INT), 2)
                                                                        AS handover_miss_pct,
       ROUND(AVG(oc.review_score), 2)                                   AS avg_review_score
FROM order_sellers os
JOIN orders_clean oc USING (order_id)
GROUP BY os.seller_id, os.seller_state
HAVING COUNT(*) >= 30;

-- name: seller_deciles
-- Rank sellers into 10 buckets by breach rate (10 = worst) and compare.
WITH ranked AS (
    SELECT *, NTILE(10) OVER (ORDER BY sla_breach_pct, handover_miss_pct) AS breach_decile
    FROM seller_scorecard
)
SELECT breach_decile,
       COUNT(*)                          AS sellers,
       SUM(orders)                       AS orders,
       ROUND(AVG(sla_breach_pct), 1)     AS avg_breach_pct,
       ROUND(AVG(handover_miss_pct), 1)  AS avg_handover_miss_pct,
       ROUND(AVG(avg_review_score), 2)   AS avg_rating
FROM ranked
GROUP BY breach_decile
ORDER BY breach_decile;

-- name: worst_sellers_per_state
-- Within each seller state, the 3 worst sellers by breach rate.
SELECT seller_state, seller_id, orders, sla_breach_pct, handover_miss_pct, avg_review_score, state_rank
FROM (
    SELECT *, RANK() OVER (PARTITION BY seller_state ORDER BY sla_breach_pct DESC, orders DESC) AS state_rank
    FROM seller_scorecard
)
WHERE state_rank <= 3
  AND seller_state IN (SELECT seller_state FROM seller_scorecard GROUP BY 1 HAVING COUNT(*) >= 20)
ORDER BY seller_state, state_rank;

-- name: failure_concentration
-- What share of all late orders comes from the worst 10% of sellers?
WITH ranked AS (
    SELECT seller_id, orders,
           ROUND(orders * sla_breach_pct / 100.0) AS late_orders,
           PERCENT_RANK() OVER (ORDER BY sla_breach_pct DESC) AS pr
    FROM seller_scorecard
)
SELECT ROUND(100.0 * SUM(orders)      FILTER (WHERE pr < 0.10) / SUM(orders), 1)      AS worst10pct_share_of_orders,
       ROUND(100.0 * SUM(late_orders) FILTER (WHERE pr < 0.10) / SUM(late_orders), 1) AS worst10pct_share_of_late_orders,
       COUNT(*) FILTER (WHERE pr < 0.10)                                              AS sellers_in_worst10pct,
       COUNT(*)                                                                       AS sellers_scored
FROM ranked;

-- name: weekly_trend_wow
-- Weekly KPIs with week-over-week change (LAG) and 4-week rolling average.
WITH weekly AS (
    SELECT DATE_TRUNC('week', purchased_at)::DATE AS week,
           COUNT(*)                               AS orders,
           100.0 * AVG(is_late::INT)              AS breach_pct,
           AVG(delivery_days)                     AS avg_delivery_days
    FROM orders_clean
    WHERE purchased_at >= '2017-01-01' AND purchased_at < '2018-08-27'
    GROUP BY 1
)
SELECT week, orders,
       ROUND(breach_pct, 2)                                                      AS breach_pct,
       ROUND(breach_pct - LAG(breach_pct) OVER (ORDER BY week), 2)                AS breach_pct_wow_change,
       ROUND(AVG(breach_pct) OVER (ORDER BY week ROWS BETWEEN 3 PRECEDING AND CURRENT ROW), 2)
                                                                                 AS breach_pct_4wk_rolling,
       ROUND(avg_delivery_days, 1)                                               AS avg_delivery_days,
       ROUND(100.0 * (orders - LAG(orders) OVER (ORDER BY week)) / LAG(orders) OVER (ORDER BY week), 1)
                                                                                 AS orders_wow_growth_pct
FROM weekly
ORDER BY week;

-- name: worst_weeks
-- Top 5 weeks by breach rate: candidate "stress events" to investigate.
WITH weekly AS (
    SELECT DATE_TRUNC('week', purchased_at)::DATE AS week,
           COUNT(*) AS orders,
           ROUND(100.0 * AVG(is_late::INT), 2) AS breach_pct
    FROM orders_clean
    WHERE purchased_at >= '2017-01-01' AND purchased_at < '2018-08-27'
    GROUP BY 1
)
SELECT *, DENSE_RANK() OVER (ORDER BY breach_pct DESC) AS rnk
FROM weekly
QUALIFY rnk <= 5
ORDER BY rnk;
