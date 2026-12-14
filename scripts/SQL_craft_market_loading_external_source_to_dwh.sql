INSERT INTO dwh.d_craftsman (craftsman_name, craftsman_address, craftsman_birthday, craftsman_email, load_dttm)
SELECT DISTINCT
       src.craftsman_name,
       src.craftsman_address,
       src.craftsman_birthday,
       src.craftsman_email,
       current_timestamp
FROM external_source.craft_products_orders src
WHERE NOT EXISTS (
    SELECT 1
    FROM dwh.d_craftsman dc
    WHERE dc.craftsman_name  = src.craftsman_name
      AND dc.craftsman_email = src.craftsman_email
);

INSERT INTO dwh.d_product (product_name, product_description, product_type, product_price, load_dttm)
SELECT DISTINCT
       src.product_name,
       src.product_description,
       src.product_type,
       src.product_price,
       current_timestamp
FROM external_source.craft_products_orders src
WHERE NOT EXISTS (
    SELECT 1
    FROM dwh.d_product dp
    WHERE dp.product_name        = src.product_name
      AND dp.product_description = src.product_description
      AND dp.product_type        = src.product_type
      AND dp.product_price       = src.product_price
);

INSERT INTO dwh.d_customer (customer_name, customer_address, customer_birthday, customer_email, load_dttm)
SELECT DISTINCT
       c.customer_name,
       c.customer_address,
       c.customer_birthday,
       c.customer_email,
       current_timestamp
FROM external_source.customers c
WHERE NOT EXISTS (
    SELECT 1
    FROM dwh.d_customer dc
    WHERE dc.customer_name  = c.customer_name
      AND dc.customer_email = c.customer_email
);

INSERT INTO dwh.f_order (product_id, craftsman_id, customer_id,
                         order_created_date, order_completion_date, order_status, load_dttm)
SELECT dp.product_id,
       dcr.craftsman_id,
       dcu.customer_id,
       src.order_created_date,
       src.order_completion_date,
       src.order_status,
       current_timestamp
FROM external_source.craft_products_orders src
JOIN external_source.customers c
       ON c.customer_id = src.customer_id
JOIN dwh.d_craftsman dcr
       ON dcr.craftsman_name  = src.craftsman_name
      AND dcr.craftsman_email = src.craftsman_email
JOIN dwh.d_customer dcu
       ON dcu.customer_name  = c.customer_name
      AND dcu.customer_email = c.customer_email
JOIN dwh.d_product dp
       ON dp.product_name        = src.product_name
      AND dp.product_description = src.product_description
      AND dp.product_type        = src.product_type
      AND dp.product_price       = src.product_price
WHERE NOT EXISTS (
    SELECT 1
    FROM dwh.f_order fo
    WHERE fo.product_id         = dp.product_id
      AND fo.craftsman_id       = dcr.craftsman_id
      AND fo.customer_id        = dcu.customer_id
      AND fo.order_created_date = src.order_created_date
);
