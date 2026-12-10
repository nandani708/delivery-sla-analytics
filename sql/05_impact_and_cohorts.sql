-- =====================================================================
-- 05_impact_and_cohorts.sql
-- Goal: translate operational failures into business impact.
--   (a) does a late FIRST order reduce repeat purchase?
--   (b) how much GMV flows through late orders / weak sellers?
--   (c) freight cost as % of order value by region (unit economics)
--   (d) impact sizing: late orders avoidable if seller handover were fixed
-- =====================================================================

-- name: first_order_cohort_retention
-- Cohort = customer's first order outcome. Repeat = any later order.
WITH customer_orders AS (
    SELECT customer_unique_id, order_id, purchased_at, is_late, review_score,
           ROW_NUMBER() OVER (PARTITION BY customer_unique_id ORDER BY purchased_at) AS order_seq,
           COUNT(*)     OVER (PARTITION BY customer_unique_id)                       AS total_orders
    FROM orders_clean
),
first_orders AS (
    SELECT * FROM customer_orders
    WHERE order_seq = 1
      AND purchased_at < '2018-03-01'      -- give every cohort 6+ months to come back
)
SELECT CASE WHEN is_late THEN 'First order late' ELSE 'First order on time' END AS cohort,
       COUNT(*)                                                 AS customers,
       ROUND(100.0 * AVG((total_orders > 1)::INT), 2)           AS repeat_rate_pct,
       ROUND(AVG(review_score), 2)                              AS first_order_rating
FROM first_orders
GROUP BY 1
ORDER BY 1;

-- name: gmv_at_risk
SELECT ROUND(SUM(item_value), 0)                                         AS total_gmv,
       ROUND(SUM(item_value) FILTER (WHERE is_late), 0)                  AS gmv_on_late_orders,
       ROUND(100.0 * SUM(item_value) FILTER (WHERE is_late) / SUM(item_value), 2)
                                                                         AS pct_gmv_on_late_orders,
       ROUND(SUM(item_value) FILTER (WHERE is_late OR review_score <= 2), 0)
                                                                         AS gmv_on_defective_orders,
       ROUND(100.0 * SUM(item_value) FILTER (WHERE is_late OR review_score <= 2) / SUM(item_value), 2)
                                                                         AS pct_gmv_on_defective_orders
FROM orders_clean;

-- name: freight_unit_economics_by_state
-- Freight as % of item value: where is last-mile most expensive AND slowest?
SELECT customer_state,
       COUNT(*)                                                       AS orders,
       ROUND(AVG(item_value), 1)                                      AS avg_basket_value,
       ROUND(100.0 * SUM(freight_value) / SUM(item_value), 1)         AS freight_pct_of_value,
       ROUND(AVG(delivery_days), 1)                                   AS avg_delivery_days,
       ROUND(100.0 * AVG(is_late::INT), 1)                            AS sla_breach_pct
FROM orders_clean
GROUP BY customer_state
HAVING COUNT(*) >= 500
ORDER BY freight_pct_of_value DESC;

-- name: impact_sizing_seller_handover
-- If every late seller handover had been on time, those orders would breach at the
-- on-time-handover rate instead. Estimated late orders avoided:
WITH rates AS (
    SELECT AVG(is_late::INT) FILTER (WHERE seller_missed_ship_deadline)     AS breach_rate_late_handover,
           AVG(is_late::INT) FILTER (WHERE NOT seller_missed_ship_deadline) AS breach_rate_ontime_handover,
           COUNT(*)          FILTER (WHERE seller_missed_ship_deadline)     AS late_handover_orders,
           COUNT(*)          FILTER (WHERE is_late)                         AS total_late_orders
    FROM orders_clean
)
SELECT late_handover_orders,
       ROUND(100 * breach_rate_late_handover, 2)                              AS breach_pct_late_handover,
       ROUND(100 * breach_rate_ontime_handover, 2)                            AS breach_pct_ontime_handover,
       ROUND(late_handover_orders * (breach_rate_late_handover - breach_rate_ontime_handover))
                                                                              AS est_late_orders_avoided,
       total_late_orders,
       ROUND(100.0 * late_handover_orders * (breach_rate_late_handover - breach_rate_ontime_handover)
             / total_late_orders, 1)                                          AS pct_of_late_orders_avoidable
FROM rates;

-- name: category_hotspots
-- Which product categories (min 1,000 orders) combine high breach and low rating?
WITH order_category AS (           -- assign each order its highest-value item's category
    SELECT order_id, category
    FROM (
        SELECT oi.order_id,
               COALESCE(t.product_category_name_english, p.product_category_name, 'unknown') AS category,
               ROW_NUMBER() OVER (PARTITION BY oi.order_id ORDER BY oi.price DESC) AS rn
        FROM order_items oi
        JOIN products p USING (product_id)
        LEFT JOIN category_translation t USING (product_category_name)
    )
    WHERE rn = 1
)
SELECT oc2.category,
       COUNT(*)                                           AS orders,
       ROUND(100.0 * AVG(oc.is_late::INT), 1)             AS sla_breach_pct,
       ROUND(AVG(oc.review_score), 2)                     AS avg_rating,
       ROUND(100.0 * SUM(oc.freight_value) / SUM(oc.item_value), 1) AS freight_pct_of_value
FROM orders_clean oc
JOIN order_category oc2 USING (order_id)
GROUP BY oc2.category
HAVING COUNT(*) >= 1000
ORDER BY sla_breach_pct DESC;
