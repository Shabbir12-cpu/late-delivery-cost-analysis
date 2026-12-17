-- 05_export.sql | Write the star schema to CSV for Power BI
\copy (SELECT order_id, customer_state, purchase_date, promised_date, delivered_date, delivery_days, days_vs_promise, is_late, delay_band, delay_band_sort, late_reason, revenue, freight, review_score, is_bad_review FROM mart.fact_orders ORDER BY purchase_date, order_id) TO 'powerbi/data/fact_orders.csv' CSV HEADER
\copy (SELECT order_id, order_item_id, product_id, seller_id, is_late, price, freight_value FROM mart.fact_order_items ORDER BY order_id, order_item_id) TO 'powerbi/data/fact_order_items.csv' CSV HEADER
\copy (SELECT * FROM mart.dim_date ORDER BY date_key) TO 'powerbi/data/dim_date.csv' CSV HEADER
\copy (SELECT * FROM mart.dim_state ORDER BY customer_state) TO 'powerbi/data/dim_state.csv' CSV HEADER
\copy (SELECT * FROM mart.dim_seller ORDER BY seller_id) TO 'powerbi/data/dim_seller.csv' CSV HEADER
\copy (SELECT * FROM mart.dim_product ORDER BY product_id) TO 'powerbi/data/dim_product.csv' CSV HEADER
