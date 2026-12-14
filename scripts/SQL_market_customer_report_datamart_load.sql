WITH
dwh_delta AS (
    SELECT
        fo.customer_id AS customer_id,
        TO_CHAR(fo.order_created_date, 'yyyy-mm') AS report_period,
        fo.load_dttm AS order_load_dttm,
        dcs.load_dttm AS customer_load_dttm,
        dp.load_dttm AS product_load_dttm
    FROM dwh.f_order fo
        INNER JOIN dwh.d_customer dcs ON fo.customer_id = dcs.customer_id
        INNER JOIN dwh.d_product dp ON fo.product_id = dp.product_id
    WHERE fo.order_created_date IS NOT NULL
      AND ((fo.load_dttm > (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart))
        OR (dcs.load_dttm > (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart))
        OR (dp.load_dttm > (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart)))
),
changed_pairs AS (
    SELECT DISTINCT customer_id, report_period
    FROM dwh_delta
),
base AS (
    SELECT
        dcs.customer_id AS customer_id,
        dcs.customer_name AS customer_name,
        dcs.customer_address AS customer_address,
        dcs.customer_birthday AS customer_birthday,
        dcs.customer_email AS customer_email,
        fo.craftsman_id AS craftsman_id,
        dp.product_type AS product_type,
        dp.product_price AS product_price,
        fo.order_id AS order_id,
        fo.order_completion_date - fo.order_created_date AS diff_order_date,
        fo.order_status AS order_status,
        TO_CHAR(fo.order_created_date, 'yyyy-mm') AS report_period
    FROM dwh.f_order fo
        INNER JOIN dwh.d_customer dcs ON fo.customer_id = dcs.customer_id
        INNER JOIN dwh.d_product dp ON fo.product_id = dp.product_id
        INNER JOIN changed_pairs cp ON cp.customer_id = fo.customer_id
                                   AND cp.report_period = TO_CHAR(fo.order_created_date, 'yyyy-mm')
),
agg AS (
    SELECT
        b.customer_id,
        b.customer_name,
        b.customer_address,
        b.customer_birthday,
        b.customer_email,
        b.report_period,
        SUM(b.product_price) AS customer_money,
        SUM(b.product_price) * 0.1 AS platform_money,
        COUNT(b.order_id) AS count_order,
        AVG(b.product_price) AS avg_price_order,
        PERCENTILE_CONT(0.5) WITHIN GROUP(ORDER BY b.diff_order_date) AS median_time_order_completed,
        SUM(CASE WHEN b.order_status = 'created' THEN 1 ELSE 0 END) AS count_order_created,
        SUM(CASE WHEN b.order_status IN ('in progress', 'in-progress') THEN 1 ELSE 0 END) AS count_order_in_progress,
        SUM(CASE WHEN b.order_status = 'delivery' THEN 1 ELSE 0 END) AS count_order_delivery,
        SUM(CASE WHEN b.order_status = 'done' THEN 1 ELSE 0 END) AS count_order_done,
        SUM(CASE WHEN b.order_status != 'done' THEN 1 ELSE 0 END) AS count_order_not_done
    FROM base b
    GROUP BY b.customer_id, b.customer_name, b.customer_address, b.customer_birthday, b.customer_email, b.report_period
),
top_category AS (
    SELECT customer_id, report_period, product_type
    FROM (
        SELECT customer_id, report_period, product_type,
               ROW_NUMBER() OVER (PARTITION BY customer_id, report_period ORDER BY COUNT(*) DESC, product_type) AS rn
        FROM base
        GROUP BY customer_id, report_period, product_type
    ) t
    WHERE rn = 1
),
top_craftsman AS (
    SELECT customer_id, report_period, craftsman_id
    FROM (
        SELECT customer_id, report_period, craftsman_id,
               ROW_NUMBER() OVER (PARTITION BY customer_id, report_period ORDER BY COUNT(*) DESC, craftsman_id) AS rn
        FROM base
        GROUP BY customer_id, report_period, craftsman_id
    ) t
    WHERE rn = 1
),
calc AS (
    SELECT
        a.customer_id,
        a.customer_name,
        a.customer_address,
        a.customer_birthday,
        a.customer_email,
        a.customer_money,
        a.platform_money,
        a.count_order,
        a.avg_price_order,
        a.median_time_order_completed,
        tc.product_type AS top_product_category,
        tm.craftsman_id AS top_craftsman_id,
        a.count_order_created,
        a.count_order_in_progress,
        a.count_order_delivery,
        a.count_order_done,
        a.count_order_not_done,
        a.report_period
    FROM agg a
        INNER JOIN top_category tc ON tc.customer_id = a.customer_id AND tc.report_period = a.report_period
        INNER JOIN top_craftsman tm ON tm.customer_id = a.customer_id AND tm.report_period = a.report_period
),
insert_delta AS (
    INSERT INTO dwh.customer_report_datamart (
        customer_id, customer_name, customer_address, customer_birthday, customer_email,
        customer_money, platform_money, count_order, avg_price_order, median_time_order_completed,
        top_product_category, top_craftsman_id,
        count_order_created, count_order_in_progress, count_order_delivery,
        count_order_done, count_order_not_done, report_period
    )
    SELECT
        c.customer_id, c.customer_name, c.customer_address, c.customer_birthday, c.customer_email,
        c.customer_money, c.platform_money, c.count_order, c.avg_price_order, c.median_time_order_completed,
        c.top_product_category, c.top_craftsman_id,
        c.count_order_created, c.count_order_in_progress, c.count_order_delivery,
        c.count_order_done, c.count_order_not_done, c.report_period
    FROM calc c
    WHERE NOT EXISTS (
        SELECT 1 FROM dwh.customer_report_datamart d
        WHERE d.customer_id = c.customer_id AND d.report_period = c.report_period
    )
),
update_delta AS (
    UPDATE dwh.customer_report_datamart d SET
        customer_name = c.customer_name,
        customer_address = c.customer_address,
        customer_birthday = c.customer_birthday,
        customer_email = c.customer_email,
        customer_money = c.customer_money,
        platform_money = c.platform_money,
        count_order = c.count_order,
        avg_price_order = c.avg_price_order,
        median_time_order_completed = c.median_time_order_completed,
        top_product_category = c.top_product_category,
        top_craftsman_id = c.top_craftsman_id,
        count_order_created = c.count_order_created,
        count_order_in_progress = c.count_order_in_progress,
        count_order_delivery = c.count_order_delivery,
        count_order_done = c.count_order_done,
        count_order_not_done = c.count_order_not_done
    FROM calc c
    WHERE d.customer_id = c.customer_id AND d.report_period = c.report_period
),
insert_load_date AS (
    INSERT INTO dwh.load_dates_customer_report_datamart (load_dttm)
    SELECT GREATEST(MAX(order_load_dttm), MAX(customer_load_dttm), MAX(product_load_dttm))
    FROM dwh_delta
    WHERE EXISTS (SELECT 1 FROM dwh_delta)
)
SELECT 'increment datamart';
