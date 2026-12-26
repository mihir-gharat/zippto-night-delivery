-- Zippto: the 12 business questions (MySQL 8)
-- Tables: orders (cleaned: orders_clean.csv), experiment_assignment, stores,
--         cost_rider_by_hour, cost_sheet, orders_raw (untouched orders.csv, Q10-Q11)
-- Night = 00:00-03:59 IST. Since launch = created_at_ist >= 2026-09-28.
USE zippto;

-- Delivered, non-test orders: used by most questions
CREATE OR REPLACE VIEW delivered AS
SELECT order_id, customer_id, store_id, city, gmv, discount, delivery_fee,
       promised_minutes, delivered_minutes, created_at_ist,
       CASE WHEN HOUR(created_at_ist) < 4 THEN 'Night' ELSE 'Day' END AS hour_band
FROM orders
WHERE status = 'DELIVERED' AND is_test = 0;

-- Refund rows (order_id ends in -R) carry a later timestamp,
-- so take city, date and hour band from the original order
CREATE OR REPLACE VIEW refunds AS
SELECT d.city, d.hour_band, d.created_at_ist, -r.gmv AS refunded_gmv
FROM orders r
JOIN delivered d ON d.order_id = REPLACE(r.order_id, '-R', '')
WHERE r.status = 'REFUNDED';

-- Q1. How many delivered orders are there after cleaning (all 16 weeks)?
SELECT COUNT(*) AS delivered_orders FROM delivered;

-- Q2. Net GMV (GMV minus refunds) by city since launch, ranked.
SELECT city, ROUND(SUM(amt), 2) AS net_gmv,
       RANK() OVER (ORDER BY SUM(amt) DESC) AS city_rank
FROM (
  SELECT city, gmv AS amt FROM delivered WHERE created_at_ist >= '2026-09-28'
  UNION ALL
  SELECT city, -refunded_gmv FROM refunds WHERE created_at_ist >= '2026-09-28'
) t
GROUP BY city
ORDER BY city_rank;

-- Q3. Share of orders since launch that are night orders (%).
SELECT ROUND(AVG(hour_band = 'Night') * 100, 2) AS night_share_pct
FROM delivered
WHERE created_at_ist >= '2026-09-28';

-- Q4. Average order value (GMV) of night and of day orders since launch.
SELECT hour_band, ROUND(AVG(gmv), 2) AS aov
FROM delivered
WHERE created_at_ist >= '2026-09-28'
GROUP BY hour_band;

-- Q5. On-time % (delivered within the promised minutes) for night and day orders since launch.
SELECT hour_band, ROUND(AVG(delivered_minutes <= promised_minutes) * 100, 2) AS on_time_pct
FROM delivered
WHERE created_at_ist >= '2026-09-28'
GROUP BY hour_band;

-- Q6. Contribution margin per order for night and day orders since launch
--     (net revenue after discounts, minus rider, packaging and night store cost,
--      including store-nights with no orders).
WITH m AS (
  SELECT d.hour_band, COUNT(*) AS n,
         SUM(c.gross_margin_on_goods * (d.gmv - d.discount) + d.delivery_fee
             - h.rider_cost_per_order - c.packaging_cost_per_order) AS margin
  FROM delivered d
  JOIN cost_rider_by_hour h ON h.hour = HOUR(d.created_at_ist)
  CROSS JOIN cost_sheet c
  WHERE d.created_at_ist >= '2026-09-28'
  GROUP BY d.hour_band
),
s AS (
  SELECT (SELECT COUNT(*) FROM stores WHERE night_enabled = 1)
       * (SELECT DATEDIFF(MAX(DATE(created_at_ist)), '2026-09-28') + 1
          FROM delivered WHERE hour_band = 'Night')
       * (SELECT night_store_cost_per_store_per_night_inr FROM cost_sheet) AS store_cost
)
SELECT m.hour_band,
       ROUND((m.margin - IF(m.hour_band = 'Night', s.store_cost, 0)) / m.n, 2) AS margin_per_order
FROM m CROSS JOIN s;

-- Q7. Which city has the most negative contribution margin per night order?
WITH m AS (
  SELECT d.city, COUNT(*) AS n,
         SUM(c.gross_margin_on_goods * (d.gmv - d.discount) + d.delivery_fee
             - h.rider_cost_per_order - c.packaging_cost_per_order) AS margin
  FROM delivered d
  JOIN cost_rider_by_hour h ON h.hour = HOUR(d.created_at_ist)
  CROSS JOIN cost_sheet c
  WHERE d.created_at_ist >= '2026-09-28' AND d.hour_band = 'Night'
  GROUP BY d.city
),
s AS (
  SELECT city,
         COUNT(*)
       * (SELECT DATEDIFF(MAX(DATE(created_at_ist)), '2026-09-28') + 1
          FROM delivered WHERE hour_band = 'Night')
       * (SELECT night_store_cost_per_store_per_night_inr FROM cost_sheet) AS store_cost
  FROM stores
  WHERE night_enabled = 1
  GROUP BY city
)
SELECT m.city, ROUND((m.margin - s.store_cost) / m.n, 2) AS margin_per_night_order
FROM m JOIN s ON s.city = m.city
ORDER BY margin_per_night_order
LIMIT 1;

-- Q8. Night repeat rate: of customers with a night order since launch, what % placed 2 or more?
SELECT ROUND(AVG(n >= 2) * 100, 2) AS night_repeat_pct
FROM (
  SELECT customer_id, COUNT(*) AS n
  FROM delivered
  WHERE created_at_ist >= '2026-09-28' AND hour_band = 'Night'
  GROUP BY customer_id
) t;

-- Q9. Refund rate (refunded GMV as % of GMV) for night and day orders since launch.
SELECT d.hour_band, ROUND(r.refunded / d.gmv * 100, 2) AS refund_rate_pct
FROM (SELECT hour_band, SUM(gmv) AS gmv FROM delivered
      WHERE created_at_ist >= '2026-09-28' GROUP BY hour_band) d
JOIN (SELECT hour_band, SUM(refunded_gmv) AS refunded FROM refunds
      WHERE created_at_ist >= '2026-09-28' GROUP BY hour_band) r
  ON r.hour_band = d.hour_band;

-- Q10. How many duplicate order rows did you remove?
SELECT COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_rows FROM orders_raw;

-- Q11. How many raw rows have timestamps in UTC?
SELECT COUNT(*) AS utc_rows FROM orders_raw WHERE created_at LIKE '%Z';

-- Q12. Experiment: night orders per assigned user in the free-delivery and control groups
--      since launch, and the % lift.
WITH u AS (
  SELECT e.customer_id, e.experiment_group, COUNT(d.order_id) AS n
  FROM experiment_assignment e
  LEFT JOIN delivered d
    ON d.customer_id = e.customer_id
   AND d.hour_band = 'Night'
   AND d.created_at_ist >= '2026-09-28'
  GROUP BY e.customer_id, e.experiment_group
),
g AS (
  SELECT experiment_group, AVG(n + 0e0) AS per_user FROM u GROUP BY experiment_group
)
SELECT ROUND(f.per_user, 4) AS free_delivery, ROUND(c.per_user, 4) AS control,
       ROUND((f.per_user / c.per_user - 1) * 100, 2) AS lift_pct
FROM g f
JOIN g c ON f.experiment_group = 'free_delivery' AND c.experiment_group = 'control';
