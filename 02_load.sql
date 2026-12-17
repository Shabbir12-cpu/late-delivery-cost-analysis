-- 02_load.sql | Run with psql from the project root, with the CSVs in data/
\copy raw.customers            FROM 'data/olist_customers_dataset.csv'            CSV HEADER
\copy raw.sellers              FROM 'data/olist_sellers_dataset.csv'              CSV HEADER
\copy raw.products             FROM 'data/olist_products_dataset.csv'             CSV HEADER
\copy raw.category_translation FROM 'data/product_category_name_translation.csv'  CSV HEADER
\copy raw.orders               FROM 'data/olist_orders_dataset.csv'               CSV HEADER
\copy raw.order_items          FROM 'data/olist_order_items_dataset.csv'          CSV HEADER
\copy raw.order_reviews        FROM 'data/olist_order_reviews_dataset.csv'        CSV HEADER
ANALYZE;
