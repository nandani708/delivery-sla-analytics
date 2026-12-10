-- =====================================================================
-- 03_defect_rate.sql
-- Goal: define an Order Defect Rate (ODR) and quantify how delivery
-- delays drive bad customer experience.
-- Defect = delivered late OR rated 1-2 stars.
-- =====================================================================

-- name: odr_headline
SELECT COUNT(*)                                                               AS orders,
       ROUND(100.0 * AVG((is_late OR review_score <= 2)::INT), 2)              AS order_defect_rate_pct,
       ROUND(100.0 * AVG((review_score <= 2)::INT), 2)                         AS low_rating_pct,
       ROUND(AVG(review_score), 2)                                             AS avg_review_score
FROM orders_clean
WHERE review_score IS NOT NULL;

-- name: rating_late_vs_on_time
SELECT CASE WHEN is_late THEN 'Late' ELSE 'On time' END     AS delivery_outcome,
       COUNT(*)                                             AS orders,
       ROUND(AVG(review_score), 2)                          AS avg_review_score,
       ROUND(100.0 * AVG((review_score = 5)::INT), 1)       AS five_star_pct,
       ROUND(100.0 * AVG((review_score <= 2)::INT), 1)      AS one_two_star_pct
FROM orders_clean
WHERE review_score IS NOT NULL
GROUP BY 1
ORDER BY 1;

-- name: rating_by_days_late_bucket
-- Dose-response: the later the order, the worse the rating?
SELECT CASE WHEN days_vs_promise <= -7 THEN '1) 7+ days early'
            WHEN days_vs_promise <= 0  THEN '2) 0-6 days early'
            WHEN days_vs_promise <= 3  THEN '3) 1-3 days late'
            WHEN days_vs_promise <= 7  THEN '4) 4-7 days late'
            ELSE                            '5) 8+ days late' END     AS bucket,
       COUNT(*)                                                         AS orders,
       ROUND(AVG(review_score), 2)                                      AS avg_review_score,
       ROUND(100.0 * AVG((review_score <= 2)::INT), 1)                  AS one_two_star_pct
FROM orders_clean
WHERE review_score IS NOT NULL
GROUP BY 1
ORDER BY 1;

-- name: low_ratings_explained_by_lateness
-- Of all 1-2 star orders, what share were late deliveries?
SELECT COUNT(*)                                          AS low_rated_orders,
       COUNT(*) FILTER (WHERE is_late)                   AS of_which_late,
       ROUND(100.0 * AVG(is_late::INT), 1)               AS pct_low_ratings_that_were_late,
       ROUND((SELECT 100.0 * AVG(is_late::INT) FROM orders_clean), 1) AS baseline_late_pct
FROM orders_clean
WHERE review_score <= 2;

-- name: promise_padding
-- Are delivery promises too conservative? (on-time orders arriving very early)
SELECT ROUND(100.0 * AVG((days_vs_promise <= -7)::INT), 1)   AS pct_orders_7plus_days_early,
       ROUND(MEDIAN(-days_vs_promise), 1)                     AS median_days_before_promise,
       ROUND(AVG(DATE_DIFF('day', CAST(purchased_at AS DATE), CAST(promised_at AS DATE))), 1)
                                                              AS avg_promised_days,
       ROUND(AVG(delivery_days), 1)                           AS avg_actual_days
FROM orders_clean;
