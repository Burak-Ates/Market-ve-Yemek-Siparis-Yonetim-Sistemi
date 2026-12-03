-- 10 | Seven independent analytical queries. Read-only; run after data loading.
USE order_management;

-- Q1. Repeat customers whose delivered order value exceeds customer average.
WITH totals AS (
    SELECT c.customer_id, c.first_name, c.last_name, COUNT(*) AS order_count,
           SUM(t.total_amount) AS spending
    FROM Customer c JOIN Address a ON a.customer_id = c.customer_id
    JOIN Orders o ON o.address_id = a.address_id
    JOIN vw_order_totals t ON t.order_id = o.order_id
    WHERE o.order_status = 'DELIVERED'
    GROUP BY c.customer_id, c.first_name, c.last_name
    HAVING COUNT(*) >= 2
)
SELECT * FROM totals WHERE spending > (SELECT AVG(spending) FROM totals)
ORDER BY spending DESC LIMIT 20;

-- Q2. Restaurant revenue ranking in each city (net order total, not cash flow).
WITH sales AS (
    SELECT r.restaurant_id, r.name, r.city, COUNT(*) AS delivered_orders,
           SUM(t.total_amount) AS revenue
    FROM Restaurant r JOIN Orders o ON o.restaurant_id = r.restaurant_id
    JOIN vw_order_totals t ON t.order_id = o.order_id
    WHERE o.order_status = 'DELIVERED'
    GROUP BY r.restaurant_id, r.name, r.city
), ranked AS (
    SELECT sales.*, DENSE_RANK() OVER (PARTITION BY city ORDER BY revenue DESC) AS city_rank
    FROM sales
)
SELECT * FROM ranked WHERE city_rank <= 5 ORDER BY city, city_rank, restaurant_id;

-- Q3. Couriers with delivery times below their vehicle-type average.
WITH stats AS (
    SELECT c.courier_id, c.vehicle_type, COUNT(*) AS deliveries,
           AVG(TIMESTAMPDIFF(SECOND,d.picked_up_at,d.delivered_at)/60.0) AS avg_minutes
    FROM Courier c JOIN Delivery d ON d.courier_id = c.courier_id
    JOIN Orders o ON o.order_id = d.order_id
    WHERE d.delivery_status = 'DELIVERED' AND o.order_status = 'DELIVERED'
    GROUP BY c.courier_id, c.vehicle_type HAVING COUNT(*) >= 5
)
SELECT s.* FROM stats s
WHERE s.avg_minutes < (SELECT AVG(x.avg_minutes) FROM stats x WHERE x.vehicle_type = s.vehicle_type)
ORDER BY avg_minutes, courier_id LIMIT 30;

-- Q4. Top market products by units sold within each category.
WITH sales AS (
    SELECT mc.market_category_id, mc.name AS category, p.market_product_id, p.product_name,
           SUM(i.quantity) AS units, SUM(i.quantity*i.unit_price) AS gross_value
    FROM MarketCategory mc JOIN MarketProduct p ON p.market_category_id = mc.market_category_id
    JOIN OrderItem i ON i.market_product_id = p.market_product_id
    JOIN Orders o ON o.order_id = i.order_id
    WHERE o.order_status = 'DELIVERED'
    GROUP BY mc.market_category_id, mc.name, p.market_product_id, p.product_name
), ranked AS (
    SELECT sales.*, DENSE_RANK() OVER (PARTITION BY market_category_id ORDER BY units DESC) AS category_rank
    FROM sales
)
SELECT * FROM ranked WHERE category_rank <= 3 ORDER BY category, category_rank, market_product_id;

-- Q5. Campaign performance, including usage vs delivered value; no causal claim.
WITH campaign_sales AS (
    SELECT c.campaign_id, c.campaign_name, COUNT(*) AS delivered_orders,
           SUM(oc.applied_discount) AS discounts, SUM(t.total_amount) AS delivered_value
    FROM Campaign c JOIN OrderCampaign oc ON oc.campaign_id = c.campaign_id
    JOIN Orders o ON o.order_id = oc.order_id JOIN vw_order_totals t ON t.order_id = o.order_id
    WHERE o.order_status = 'DELIVERED'
    GROUP BY c.campaign_id,c.campaign_name
)
SELECT *, delivered_value / NULLIF(delivered_orders,0) AS avg_order_value
FROM campaign_sales WHERE delivered_orders >= (SELECT AVG(delivered_orders) FROM campaign_sales)
ORDER BY delivered_value DESC;

-- Q6. Month-over-month delivered sales by order type.
WITH monthly AS (
    SELECT DATE_FORMAT(o.created_at,'%Y-%m-01') AS month_start,
           IF(o.warehouse_id IS NULL,'YEMEK','MARKET') AS service_type,
           COUNT(*) AS delivered_orders, SUM(t.total_amount) AS revenue
    FROM Orders o JOIN Address a ON a.address_id = o.address_id
    JOIN Customer c ON c.customer_id = a.customer_id
    JOIN vw_order_totals t ON t.order_id = o.order_id
    WHERE o.order_status = 'DELIVERED'
    GROUP BY DATE_FORMAT(o.created_at,'%Y-%m-01'), IF(o.warehouse_id IS NULL,'YEMEK','MARKET')
), lagged AS (
    SELECT monthly.*, LAG(revenue) OVER (PARTITION BY service_type ORDER BY month_start) AS previous_revenue
    FROM monthly
)
SELECT *, ROUND(100*(revenue-previous_revenue)/NULLIF(previous_revenue,0),2) AS growth_pct
FROM lagged ORDER BY service_type,month_start;

-- Q7. Restaurant ratings above global delivered-order average, with sample-size floor.
SELECT r.restaurant_id,r.name,COUNT(rv.review_id) AS review_count,ROUND(AVG(rv.rating),2) AS avg_rating
FROM Restaurant r JOIN Orders o ON o.restaurant_id = r.restaurant_id
JOIN Review rv ON rv.order_id = o.order_id
WHERE o.order_status = 'DELIVERED'
GROUP BY r.restaurant_id,r.name
HAVING COUNT(rv.review_id) >= 10 AND AVG(rv.rating) > (
    SELECT AVG(v.rating) FROM Review v JOIN Orders x ON x.order_id=v.order_id
    WHERE x.order_status='DELIVERED' AND x.restaurant_id IS NOT NULL
)
ORDER BY avg_rating DESC,review_count DESC;
