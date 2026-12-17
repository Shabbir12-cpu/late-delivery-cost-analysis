-- 04_analysis.sql | Nine business questions on late deliveries

-- Q1. How big is the problem? (aggregation, FILTER)
SELECT COUNT(*)                                                        AS delivered_orders,
       SUM(is_late)                                                    AS late_orders,
       ROUND(100.0 * AVG(is_late), 1)                                  AS late_pct,
       ROUND(AVG(delivery_days), 1)                                    AS avg_delivery_days,
       ROUND(AVG(review_score) FILTER (WHERE is_late = 0), 2)          AS score_on_time,
       ROUND(AVG(review_score) FILTER (WHERE is_late = 1), 2)          AS score_late
FROM mart.fact_orders;

-- Q2. How late is "too late"? (ordered bands)
SELECT delay_band, COUNT(*) AS orders,
       ROUND(AVG(review_score), 2)          AS avg_score,
       ROUND(100.0 * AVG(is_bad_review), 1) AS bad_review_pct
FROM mart.fact_orders
GROUP BY delay_band, delay_band_sort
ORDER BY delay_band_sort;

-- Q3. How many bad (1-2 star) reviews are linked to lateness? (CTE)
-- Excess = bad reviews on late orders minus what we would expect at the on-time rate.
-- This is an association, not proof of cause.
WITH r AS (
    SELECT is_late, COUNT(review_score) AS reviewed, SUM(is_bad_review) AS bad
    FROM mart.fact_orders GROUP BY is_late
), p AS (
    SELECT MAX(bad)      FILTER (WHERE is_late = 1)::numeric AS late_bad,
           MAX(reviewed) FILTER (WHERE is_late = 1)::numeric AS late_reviewed,
           MAX(bad)      FILTER (WHERE is_late = 0)::numeric AS ontime_bad,
           MAX(reviewed) FILTER (WHERE is_late = 0)::numeric AS ontime_reviewed
    FROM r
)
SELECT late_bad, late_bad + ontime_bad                                       AS all_bad,
       ROUND(100 * late_bad / (late_bad + ontime_bad), 1)                    AS late_share_of_bad_pct,
       ROUND(late_bad - late_reviewed * ontime_bad / ontime_reviewed)        AS excess_bad_reviews
FROM p;

-- Q4. When did it go wrong? (LAG, 3-month moving average)
WITH m AS (
    SELECT DATE_TRUNC('month', purchase_date)::date AS month,
           COUNT(*) AS orders, SUM(is_late) AS late
    FROM mart.fact_orders GROUP BY 1
)
SELECT month, orders,
       ROUND(100.0 * late / orders, 1)                                                AS late_pct,
       ROUND(100.0 * late / orders
             - LAG(100.0 * late / orders) OVER (ORDER BY month), 1)                   AS change_pts,
       ROUND(100.0 * SUM(late)   OVER w / SUM(orders) OVER w, 1)                      AS late_pct_3m
FROM m
WINDOW w AS (ORDER BY month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
ORDER BY month;

-- Q5. Who causes the delay: the seller or the carrier? (window over aggregate)
SELECT late_reason, COUNT(*) AS late_orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS share_pct
FROM mart.fact_orders
WHERE is_late = 1
GROUP BY late_reason
ORDER BY late_orders DESC;

-- Q6. Which states are worst? (RANK, comparison with the national rate)
WITH s AS (
    SELECT customer_state, COUNT(*) AS orders, SUM(is_late) AS late
    FROM mart.fact_orders GROUP BY customer_state
), ranked AS (               -- totals cover every state, before small ones are hidden
    SELECT customer_state, orders, late,
           100.0 * late / orders                            AS late_pct,
           100.0 * SUM(late) OVER () / SUM(orders) OVER ()  AS national_pct,
           RANK() OVER (ORDER BY late DESC)                 AS rank_by_volume,
           100.0 * late / SUM(late) OVER ()                 AS share_of_late
    FROM s
)
SELECT customer_state, orders, late AS late_orders,
       ROUND(late_pct, 1)                AS late_pct,
       ROUND(late_pct - national_pct, 1) AS vs_national_pts,
       rank_by_volume,
       ROUND(share_of_late, 1)           AS share_of_late_pct
FROM ranked
WHERE orders >= 300
ORDER BY late DESC;

-- Q7. Which sellers have a late rate at least 2x the average? (NTILE, HAVING)
WITH seller_order AS (
    SELECT DISTINCT seller_id, order_id, is_late FROM mart.fact_order_items
), s AS (
    SELECT seller_id, COUNT(*) AS orders, SUM(is_late) AS late,
           1.0 * SUM(is_late) / COUNT(*) AS late_rate
    FROM seller_order GROUP BY seller_id HAVING COUNT(*) >= 50
), ranked AS (               -- decile across all sellers with 50+ orders
    SELECT *, NTILE(10) OVER (ORDER BY late_rate DESC, seller_id) AS late_rate_decile FROM s
)
SELECT d.seller_label, d.seller_state, s.orders, s.late AS late_orders,
       ROUND(100 * s.late_rate, 1) AS late_pct, s.late_rate_decile
FROM ranked s JOIN mart.dim_seller d USING (seller_id)
WHERE s.late_rate >= 2 * (SELECT AVG(is_late) FROM mart.fact_orders)
ORDER BY s.late DESC;

-- Q8. Do customers come back after a late first order? (EXISTS, fixed follow-up window)
-- Follows each customer for 180 days after their first order was delivered.
-- First orders delivered after 2018-03-01 are left out: the data ends in August 2018,
-- so they would not have a full 180 days.
SELECT f.is_late, COUNT(*) AS first_time_customers,
       COUNT(*) FILTER (WHERE x.came_back)                             AS came_back,
       ROUND(100.0 * COUNT(*) FILTER (WHERE x.came_back) / COUNT(*), 2) AS repeat_pct
FROM mart.fact_orders f
CROSS JOIN LATERAL (
    SELECT EXISTS (SELECT 1 FROM mart.fact_orders n
                   WHERE n.customer_unique_id = f.customer_unique_id
                     AND n.purchase_date >  f.delivered_date
                     AND n.purchase_date <= f.delivered_date + 180) AS came_back
) x
WHERE f.customer_order_no = 1
  AND f.delivered_date <= DATE '2018-03-01'
GROUP BY f.is_late
ORDER BY f.is_late;

-- Q9. What if customers in the worst states were promised a more realistic date?
-- Re-scores past orders as if the promised date had been N days later.
-- Limits: assumes the same deliveries, and that a later date would not lose sales.
SELECT extra_days,
       COUNT(*) FILTER (WHERE days_vs_promise - added > 0)                         AS late_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE days_vs_promise - added > 0) / COUNT(*), 1) AS late_pct
FROM (
    SELECT f.days_vs_promise, e.extra_days,
           CASE WHEN s.high_late_state = 1 THEN e.extra_days ELSE 0 END AS added
    FROM mart.fact_orders f
    CROSS JOIN (VALUES (0), (2), (3), (5), (7)) AS e(extra_days)
    JOIN mart.dim_state s USING (customer_state)
) t
GROUP BY extra_days
ORDER BY extra_days;
