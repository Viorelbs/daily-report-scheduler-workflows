-- Sales for one day, by product category (Google public dataset).
-- @report_date is passed by the workflow as a query parameter.
SELECT
  @report_date AS report_date,
  p.category AS category,
  COUNT(DISTINCT oi.order_id) AS orders,
  COUNT(*) AS items_sold,
  ROUND(SUM(oi.sale_price), 2) AS sales_usd
FROM `bigquery-public-data.thelook_ecommerce.order_items` AS oi
JOIN `bigquery-public-data.thelook_ecommerce.products` AS p
  ON p.id = oi.product_id
WHERE DATE(oi.created_at, 'Europe/Bucharest') = @report_date
  AND oi.status NOT IN ('Cancelled', 'Returned')
GROUP BY category
ORDER BY sales_usd DESC
