-- 03_star_schema.sql | Clean the raw tables into a star schema for Power BI
-- Scope: delivered orders with a delivery date, purchased Jan 2017 to Aug 2018.
--        (2016 has only a few hundred orders and gaps between months.)
-- "Late" = delivered on a calendar day after the date promised to the customer.

DROP TABLE IF EXISTS mart.fact_order_items, mart.fact_orders,
                     mart.dim_seller, mart.dim_product, mart.dim_state, mart.dim_date CASCADE;

CREATE TABLE mart.dim_date AS
SELECT d::date                             AS date_key,
       EXTRACT(year  FROM d)::int          AS year,
       EXTRACT(month FROM d)::int          AS month_no,
       TO_CHAR(d, 'Mon YYYY')              AS month_label,
       EXTRACT(year FROM d)::int * 100 + EXTRACT(month FROM d)::int AS month_sort,
       DATE_TRUNC('month', d)::date        AS month_start
FROM generate_series('2017-01-01'::date, '2018-12-31'::date, '1 day') AS d;
ALTER TABLE mart.dim_date ADD PRIMARY KEY (date_key);

CREATE TABLE mart.dim_product AS
SELECT p.product_id,
       INITCAP(REPLACE(COALESCE(t.product_category_name_english,
                                p.product_category_name, 'unknown'), '_', ' ')) AS category
FROM raw.products p
LEFT JOIN raw.category_translation t USING (product_category_name);
ALTER TABLE mart.dim_product ADD PRIMARY KEY (product_id);

CREATE TABLE mart.fact_orders AS
WITH latest_review AS (          -- 547 orders have several reviews: keep the latest
    SELECT order_id, review_score,
           ROW_NUMBER() OVER (PARTITION BY order_id
                              ORDER BY review_answer_timestamp DESC, review_id) AS rn
    FROM raw.order_reviews
), items AS (
    SELECT order_id,
           SUM(price)               AS revenue,
           SUM(freight_value)       AS freight,
           MAX(shipping_limit_date) AS shipping_limit
    FROM raw.order_items
    GROUP BY order_id
), base AS (
    SELECT o.order_id, c.customer_unique_id, c.customer_state,
           o.order_purchase_timestamp                  AS purchased_at,
           o.order_purchase_timestamp::date            AS purchase_date,
           o.order_delivered_customer_date::date       AS delivered_date,
           o.order_estimated_delivery_date::date       AS promised_date,
           o.order_delivered_customer_date::date - o.order_purchase_timestamp::date      AS delivery_days,
           o.order_delivered_customer_date::date - o.order_estimated_delivery_date::date AS days_vs_promise,
           (o.order_delivered_carrier_date > i.shipping_limit)                           AS seller_shipped_late,
           i.revenue, i.freight, r.review_score
    FROM raw.orders o
    JOIN raw.customers c USING (customer_id)
    JOIN items i         USING (order_id)
    LEFT JOIN latest_review r ON r.order_id = o.order_id AND r.rn = 1
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_purchase_timestamp >= '2017-01-01'
      AND o.order_purchase_timestamp <  '2018-09-01'
)
SELECT order_id, customer_unique_id, customer_state, purchased_at, purchase_date, delivered_date, promised_date,
       delivery_days, days_vs_promise,
       CASE WHEN days_vs_promise > 0 THEN 1 ELSE 0 END AS is_late,
       CASE WHEN days_vs_promise <= 0 THEN 'On time'
            WHEN days_vs_promise <= 3 THEN '1-3 days late'
            WHEN days_vs_promise <= 7 THEN '4-7 days late'
            WHEN days_vs_promise <= 14 THEN '8-14 days late'
            ELSE '15+ days late' END                   AS delay_band,
       CASE WHEN days_vs_promise <= 0 THEN 0 WHEN days_vs_promise <= 3 THEN 1
            WHEN days_vs_promise <= 7 THEN 2 WHEN days_vs_promise <= 14 THEN 3 ELSE 4 END AS delay_band_sort,
       CASE WHEN days_vs_promise <= 0 THEN 'Not late'
            WHEN seller_shipped_late  THEN 'Seller shipped late'
            WHEN NOT seller_shipped_late THEN 'Carrier took too long'
            ELSE 'Unknown' END                         AS late_reason,
       revenue, freight, review_score,
       CASE WHEN review_score <= 2 THEN 1 WHEN review_score IS NOT NULL THEN 0 END AS is_bad_review,
       ROW_NUMBER() OVER (PARTITION BY customer_unique_id ORDER BY purchased_at, order_id) AS customer_order_no
FROM base;
ALTER TABLE mart.fact_orders ADD PRIMARY KEY (order_id);
CREATE INDEX ix_fact_orders_customer ON mart.fact_orders (customer_unique_id);

CREATE TABLE mart.fact_order_items AS
SELECT i.order_id, i.order_item_id, i.product_id, i.seller_id, f.purchase_date, f.is_late, i.price, i.freight_value
FROM raw.order_items i JOIN mart.fact_orders f USING (order_id);
ALTER TABLE mart.fact_order_items ADD PRIMARY KEY (order_id, order_item_id);

CREATE TABLE mart.dim_seller AS
SELECT s.seller_id, 'Seller ' || UPPER(LEFT(s.seller_id, 6)) AS seller_label,
       INITCAP(s.seller_city) AS seller_city, s.seller_state,
       CASE WHEN COUNT(DISTINCT i.order_id) >= 50 THEN '50+ orders' ELSE 'Under 50 orders' END AS seller_size
FROM raw.sellers s
LEFT JOIN mart.fact_order_items i USING (seller_id)
GROUP BY s.seller_id;
ALTER TABLE mart.dim_seller ADD PRIMARY KEY (seller_id);

-- high_late_state marks states with 300+ orders and a late rate of 10% or more
CREATE TABLE mart.dim_state AS
WITH names (customer_state, state_name, region) AS (VALUES
    ('AC','Acre','North'), ('AL','Alagoas','Northeast'), ('AM','Amazonas','North'), ('AP','Amapa','North'),
    ('BA','Bahia','Northeast'), ('CE','Ceara','Northeast'), ('DF','Distrito Federal','Central-West'),
    ('ES','Espirito Santo','Southeast'), ('GO','Goias','Central-West'), ('MA','Maranhao','Northeast'),
    ('MG','Minas Gerais','Southeast'), ('MS','Mato Grosso do Sul','Central-West'), ('MT','Mato Grosso','Central-West'),
    ('PA','Para','North'), ('PB','Paraiba','Northeast'), ('PE','Pernambuco','Northeast'), ('PI','Piaui','Northeast'),
    ('PR','Parana','South'), ('RJ','Rio de Janeiro','Southeast'), ('RN','Rio Grande do Norte','Northeast'),
    ('RO','Rondonia','North'), ('RR','Roraima','North'), ('RS','Rio Grande do Sul','South'),
    ('SC','Santa Catarina','South'), ('SE','Sergipe','Northeast'), ('SP','Sao Paulo','Southeast'), ('TO','Tocantins','North')
)
SELECT n.customer_state, n.state_name, n.region,
       CASE WHEN COUNT(f.order_id) >= 300 AND AVG(f.is_late) >= 0.10 THEN 1 ELSE 0 END AS high_late_state
FROM names n LEFT JOIN mart.fact_orders f USING (customer_state)
GROUP BY n.customer_state, n.state_name, n.region;
ALTER TABLE mart.dim_state ADD PRIMARY KEY (customer_state);
