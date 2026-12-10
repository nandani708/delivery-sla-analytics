-- =====================================================================
-- 01_data_hygiene.sql
-- Goal: audit raw data quality, then build ONE clean, analysis-ready
-- order-level table (orders_clean) that every later module reads from.
-- =====================================================================

-- name: hygiene_checks
-- Each row = one data-quality rule and how many records break it.
SELECT 'orders: duplicate order_id' AS check_name,
       COUNT(*) - COUNT(DISTINCT order_id) AS failing_rows
FROM orders
UNION ALL
SELECT 'orders: delivered but no delivery timestamp',
       COUNT(*) FILTER (WHERE order_status = 'delivered' AND order_delivered_customer_date IS NULL)
FROM orders
UNION ALL
SELECT 'orders: delivered before purchase (impossible)',
       COUNT(*) FILTER (WHERE order_delivered_customer_date < order_purchase_timestamp)
FROM orders
UNION ALL
SELECT 'orders: handed to carrier before approval',
       COUNT(*) FILTER (WHERE order_delivered_carrier_date < order_approved_at)
FROM orders
UNION ALL
SELECT 'orders: delivered to customer before carrier pickup',
       COUNT(*) FILTER (WHERE order_delivered_customer_date < order_delivered_carrier_date)
FROM orders
UNION ALL
SELECT 'reviews: orders with more than one review',
       COUNT(*) FROM (SELECT order_id FROM reviews GROUP BY order_id HAVING COUNT(*) > 1)
UNION ALL
SELECT 'products: missing category',
       COUNT(*) FILTER (WHERE product_category_name IS NULL)
FROM products;

-- Build the clean layer ------------------------------------------------
-- Rules applied:
--   * keep only delivered orders with all key timestamps present
--   * drop impossible sequences (delivered before purchase / before pickup)
--   * one review per order (latest answer wins) to avoid double counting
--   * seller deadline = latest shipping_limit_date across the order's items
CREATE OR REPLACE TABLE orders_clean AS
WITH item_agg AS (                         -- order-level item facts
    SELECT order_id,
           COUNT(*)                    AS n_items,
           COUNT(DISTINCT seller_id)   AS n_sellers,
           SUM(price)                  AS item_value,
           SUM(freight_value)          AS freight_value,
           MAX(shipping_limit_date)    AS seller_ship_deadline
    FROM order_items
    GROUP BY order_id
),
review_dedup AS (                          -- keep latest review per order
    SELECT order_id, review_score
    FROM (
        SELECT order_id, review_score,
               ROW_NUMBER() OVER (PARTITION BY order_id
                                  ORDER BY review_answer_timestamp DESC) AS rn
        FROM reviews
    )
    WHERE rn = 1
)
SELECT o.order_id,
       c.customer_unique_id,
       c.customer_state,
       o.order_purchase_timestamp                       AS purchased_at,
       o.order_approved_at                              AS approved_at,
       o.order_delivered_carrier_date                   AS carrier_pickup_at,
       o.order_delivered_customer_date                  AS delivered_at,
       o.order_estimated_delivery_date                  AS promised_at,
       i.seller_ship_deadline,
       i.n_items, i.n_sellers, i.item_value, i.freight_value,
       r.review_score,
       -- core delivery metrics
       DATE_DIFF('hour', o.order_purchase_timestamp, o.order_delivered_customer_date) / 24.0 AS delivery_days,
       DATE_DIFF('day', CAST(o.order_estimated_delivery_date AS DATE),
                        CAST(o.order_delivered_customer_date AS DATE))                     AS days_vs_promise,
       (CAST(o.order_delivered_customer_date AS DATE)
            > CAST(o.order_estimated_delivery_date AS DATE))                               AS is_late,
       (o.order_delivered_carrier_date > i.seller_ship_deadline)                           AS seller_missed_ship_deadline,
       -- stage durations (for root cause)
       DATE_DIFF('hour', o.order_approved_at, o.order_delivered_carrier_date) / 24.0       AS seller_dispatch_days,
       DATE_DIFF('hour', o.order_delivered_carrier_date, o.order_delivered_customer_date) / 24.0 AS carrier_transit_days,
       DATE_TRUNC('month', o.order_purchase_timestamp)                                    AS order_month
FROM orders o
JOIN customers c  USING (customer_id)
JOIN item_agg  i  USING (order_id)
LEFT JOIN review_dedup r USING (order_id)
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.order_delivered_carrier_date  IS NOT NULL
  AND o.order_approved_at             IS NOT NULL
  AND o.order_delivered_customer_date >= o.order_purchase_timestamp
  AND o.order_delivered_customer_date >= o.order_delivered_carrier_date;

-- Order-seller grain table for seller analytics (an order can have >1 seller)
CREATE OR REPLACE TABLE order_sellers AS
SELECT oi.order_id, oi.seller_id, s.seller_state,
       SUM(oi.price)               AS seller_item_value,
       MAX(oi.shipping_limit_date) AS seller_ship_deadline
FROM order_items oi
JOIN sellers s USING (seller_id)
GROUP BY oi.order_id, oi.seller_id, s.seller_state;

-- name: clean_layer_summary
SELECT (SELECT COUNT(*) FROM orders)                                     AS raw_orders,
       (SELECT COUNT(*) FROM orders WHERE order_status = 'delivered')    AS delivered_orders,
       COUNT(*)                                                          AS clean_orders,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM orders WHERE order_status = 'delivered'), 2)
                                                                         AS pct_delivered_retained,
       COUNT(DISTINCT customer_unique_id)                                AS unique_customers,
       ROUND(SUM(item_value), 0)                                         AS gmv_brl
FROM orders_clean;
