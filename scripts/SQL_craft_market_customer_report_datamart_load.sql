DROP TABLE IF EXISTS dwh.tmp_changed_pairs;
CREATE TABLE dwh.tmp_changed_pairs AS
SELECT DISTINCT
       fo.customer_id,
       to_char(fo.order_created_date, 'yyyy-mm') AS report_period
FROM dwh.f_order fo
JOIN dwh.d_customer dc ON dc.customer_id = fo.customer_id
JOIN dwh.d_product  dp ON dp.product_id  = fo.product_id
WHERE fo.order_created_date IS NOT NULL
  AND (   fo.load_dttm > (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart)
       OR dc.load_dttm > (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart)
       OR dp.load_dttm > (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart));

DELETE FROM dwh.customer_report_datamart d
USING dwh.tmp_changed_pairs p
WHERE d.customer_id = p.customer_id
  AND d.report_period = p.report_period;

INSERT INTO dwh.customer_report_datamart (
    customer_id, customer_name, customer_address, customer_birthday, customer_email,
    customer_money, platform_money, count_order, avg_price_order, median_time_order_completed,
    top_product_category, top_craftsman_id,
    count_order_created, count_order_in_progress, count_order_delivery,
    count_order_done, count_order_not_done, report_period
)
WITH base AS (
    SELECT dc.customer_id,
           dc.customer_name,
           dc.customer_address,
           dc.customer_birthday,
           dc.customer_email,
           fo.craftsman_id,
           dp.product_type,
           dp.product_price,
           fo.order_created_date,
           fo.order_completion_date,
           fo.order_status,
           to_char(fo.order_created_date, 'yyyy-mm') AS report_period
    FROM dwh.f_order fo
    JOIN dwh.d_customer dc ON dc.customer_id = fo.customer_id
    JOIN dwh.d_product  dp ON dp.product_id  = fo.product_id
    JOIN dwh.tmp_changed_pairs p
         ON p.customer_id   = fo.customer_id
        AND p.report_period = to_char(fo.order_created_date, 'yyyy-mm')
),
agg AS (
    SELECT customer_id, customer_name, customer_address, customer_birthday, customer_email, report_period,
           sum(product_price)                                         AS customer_money,
           sum(product_price) * 0.1                                   AS platform_money,
           count(*)                                                   AS count_order,
           avg(product_price)                                         AS avg_price_order,
           percentile_cont(0.5) WITHIN GROUP (
               ORDER BY (order_completion_date - order_created_date)
           ) FILTER (WHERE order_status = 'done'
                       AND order_completion_date IS NOT NULL)         AS median_time_order_completed,
           count(*) FILTER (WHERE order_status = 'created')                       AS count_order_created,
           count(*) FILTER (WHERE order_status IN ('in progress', 'in-progress')) AS count_order_in_progress,
           count(*) FILTER (WHERE order_status = 'delivery')                      AS count_order_delivery,
           count(*) FILTER (WHERE order_status = 'done')                          AS count_order_done,
           count(*) FILTER (WHERE order_status <> 'done')                         AS count_order_not_done
    FROM base
    GROUP BY customer_id, customer_name, customer_address, customer_birthday, customer_email, report_period
),
top_category AS (
    SELECT customer_id, report_period, product_type,
           ROW_NUMBER() OVER (PARTITION BY customer_id, report_period
                              ORDER BY count(*) DESC, product_type) AS rn
    FROM base
    GROUP BY customer_id, report_period, product_type
),
top_craftsman AS (
    SELECT customer_id, report_period, craftsman_id,
           ROW_NUMBER() OVER (PARTITION BY customer_id, report_period
                              ORDER BY count(*) DESC, craftsman_id) AS rn
    FROM base
    GROUP BY customer_id, report_period, craftsman_id
)
SELECT a.customer_id, a.customer_name, a.customer_address, a.customer_birthday, a.customer_email,
       a.customer_money, a.platform_money, a.count_order, a.avg_price_order,
       a.median_time_order_completed,
       tc.product_type, tm.craftsman_id,
       a.count_order_created, a.count_order_in_progress, a.count_order_delivery,
       a.count_order_done, a.count_order_not_done, a.report_period
FROM agg a
JOIN top_category  tc ON tc.customer_id = a.customer_id AND tc.report_period = a.report_period AND tc.rn = 1
JOIN top_craftsman tm ON tm.customer_id = a.customer_id AND tm.report_period = a.report_period AND tm.rn = 1;

INSERT INTO dwh.load_dates_customer_report_datamart (load_dttm)
VALUES (current_timestamp);

DROP TABLE IF EXISTS dwh.tmp_changed_pairs;
