/*
 * BIL372 | Market and Food Order Management
 * Read models and reporting
 * Public view names and column order are retained.
 * Target: MySQL 8.0
 */

USE order_management;

-- ============================================================
-- 01. Customer and Address Management
-- ============================================================

-- View 01: List customer addresses and their formatted delivery text.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_customer_addresses AS
SELECT
    a.address_id,
    a.customer_id,
    a.title,
    a.city,
    a.district,
    a.address_detail,
    a.latitude,
    a.longitude,
    CONCAT(a.address_detail, ', ', a.district, ', ', a.city) AS full_address,
    a.is_default,
    a.is_active
FROM Address a;

-- ============================================================
-- 02. Market Catalog and Inventory
-- ============================================================

-- View 02: Show stock, reservations and sellable quantity per warehouse/product.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_market_inventory AS
SELECT
    i.inventory_id,
    i.warehouse_id,
    w.name AS warehouse_name,
    w.city,
    w.district,
    w.is_active AS warehouse_is_active,
    p.market_product_id,
    p.product_name,
    p.market_category_id,
    c.name AS category_name,
    p.description,
    p.barcode,
    p.unit,
    p.unit_price,
    p.is_active AS product_is_active,
    i.quantity,
    i.reserved_quantity,
    i.quantity - i.reserved_quantity AS available_quantity,
    i.last_updated
FROM Inventory i
INNER JOIN Warehouse w ON w.warehouse_id = i.warehouse_id
INNER JOIN MarketProduct p ON p.market_product_id = i.market_product_id
INNER JOIN MarketCategory c ON c.market_category_id = p.market_category_id;

-- View 03: List currently sellable market products by warehouse.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_available_market_products AS
SELECT
    warehouse_id,
    warehouse_name,
    city,
    district,
    market_product_id,
    product_name,
    market_category_id,
    category_name,
    description,
    barcode,
    unit,
    unit_price,
    available_quantity
FROM vw_market_inventory
WHERE available_quantity > 0
  AND (warehouse_is_active, product_is_active) = (TRUE, TRUE);

-- ============================================================
-- 03. Restaurant and Food Catalog
-- ============================================================

-- View 04: List restaurants' full menus, including unavailable items.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_restaurant_menu AS
SELECT
    r.restaurant_id,
    r.name AS restaurant_name,
    r.city,
    r.district,
    r.is_active AS restaurant_is_active,
    r.is_open,
    r.minimum_order_amount,
    r.estimated_prep_time,
    f.food_item_id,
    f.food_name,
    f.food_category_id,
    c.name AS category_name,
    f.description,
    f.price,
    f.preparation_time,
    f.is_available
FROM FoodItem f
INNER JOIN Restaurant r ON r.restaurant_id = f.restaurant_id
INNER JOIN FoodCategory c ON c.food_category_id = f.food_category_id;

-- View 05: List currently orderable food from active, open restaurants.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_available_food_items AS
SELECT
    restaurant_id,
    restaurant_name,
    city,
    district,
    minimum_order_amount,
    estimated_prep_time,
    food_item_id,
    food_name,
    food_category_id,
    category_name,
    description,
    price,
    preparation_time
FROM vw_restaurant_menu
WHERE (restaurant_is_active, is_open, is_available) = (TRUE, TRUE, TRUE);

-- ============================================================
-- 04. Cart Management
-- ============================================================

-- View 06: Resolve cart product names, current prices and line totals.
-- Stock and availability flags are informational, not reservations.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_cart_item_details AS
SELECT
    ci.cart_item_id,
    ci.cart_id,
    c.customer_id,
    c.cart_type,
    c.warehouse_id,
    c.restaurant_id,
    ci.market_product_id,
    ci.food_item_id,
    IF(ci.market_product_id IS NOT NULL, mp.product_name, f.food_name) AS product_name,
    ci.quantity,
    IF(ci.market_product_id IS NOT NULL, mp.unit_price, f.price) AS unit_price,
    ci.quantity * IF(ci.market_product_id IS NOT NULL, mp.unit_price, f.price) AS line_total,
    CASE WHEN c.cart_type = 'MARKET' THEN i.quantity - i.reserved_quantity
            ELSE NULL END AS available_quantity,
    CASE WHEN c.cart_type = 'MARKET' THEN
                CASE WHEN w.is_active = TRUE AND mp.is_active = TRUE
                           AND i.quantity - i.reserved_quantity >= ci.quantity
                     THEN TRUE ELSE FALSE END
            ELSE IF(r.is_active = TRUE AND r.is_open = TRUE
                            AND f.is_available = TRUE AND f.restaurant_id = c.restaurant_id, TRUE, FALSE)
       END AS is_orderable,
    ci.added_at
FROM CartItem ci
INNER JOIN Cart c ON c.cart_id = ci.cart_id
LEFT JOIN MarketProduct mp ON mp.market_product_id = ci.market_product_id
LEFT JOIN FoodItem f ON f.food_item_id = ci.food_item_id
LEFT JOIN Warehouse w ON w.warehouse_id = c.warehouse_id
LEFT JOIN Restaurant r ON r.restaurant_id = c.restaurant_id
LEFT JOIN Inventory i ON i.warehouse_id = c.warehouse_id
                     AND i.market_product_id = ci.market_product_id;

-- View 07: Compute cart subtotal and quantities; retain empty carts.
-- Delivery fee, campaign and final checkout validation belong to procedures.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_cart_totals AS
SELECT
    c.cart_id,
    c.customer_id,
    c.cart_type,
    c.warehouse_id,
    c.restaurant_id,
    COUNT(d.cart_item_id) AS item_count,
    COALESCE(SUM(d.quantity), 0) AS total_quantity,
    COALESCE(SUM(d.line_total), 0.00) AS subtotal,
    SUM(IF(d.cart_item_id IS NOT NULL AND d.is_orderable = FALSE, 1, 0)) AS unavailable_item_count,
    c.updated_at
FROM Cart c
LEFT JOIN vw_cart_item_details d ON d.cart_id = c.cart_id
GROUP BY c.cart_id, c.customer_id, c.cart_type, c.warehouse_id,
         c.restaurant_id, c.updated_at;

-- ============================================================
-- 05. Order Management and Historical Amounts
-- ============================================================

-- View 08: Show immutable order line snapshots and calculated line totals.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_order_item_details AS
SELECT
    oi.order_item_id,
    oi.order_id,
    a.customer_id,
    oi.market_product_id,
    oi.food_item_id,
    IF(oi.market_product_id IS NOT NULL, 'MARKET', 'YEMEK') AS item_type,
    oi.product_name_snapshot,
    oi.quantity,
    oi.unit_price,
    oi.quantity * oi.unit_price AS line_total
FROM OrderItem oi
INNER JOIN Orders o ON o.order_id = oi.order_id
INNER JOIN Address a ON a.address_id = o.address_id;

-- View 09: Calculate historical order totals; aggregate items before joining.
-- One row per order. Never use current catalog prices or current campaign values.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_order_totals AS
WITH item_rollup AS (
    SELECT
        order_id,
        COUNT(*) AS item_count,
        SUM(quantity) AS total_quantity,
        SUM(quantity * unit_price) AS subtotal
    FROM OrderItem
    GROUP BY order_id
)
SELECT
    o.order_id,
    COALESCE(s.item_count, 0) AS item_count,
    COALESCE(s.total_quantity, 0) AS total_quantity,
    COALESCE(s.subtotal, 0.00) AS subtotal,
    o.delivery_fee,
    COALESCE(oc.applied_discount, 0.00) AS applied_discount,
    COALESCE(s.subtotal, 0.00) + o.delivery_fee
           - COALESCE(oc.applied_discount, 0.00) AS total_amount
FROM Orders o
LEFT JOIN item_rollup s ON s.order_id = o.order_id
LEFT JOIN OrderCampaign oc ON oc.order_id = o.order_id;

-- View 10: List orders, derived customer/type, totals and payment deadline.
-- Source names are current labels; delivery text and amounts are historical.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_order_summary AS
SELECT
    o.order_id,
    a.customer_id,
    o.address_id,
    IF(o.warehouse_id IS NOT NULL, 'MARKET', 'YEMEK') AS order_type,
    o.warehouse_id,
    o.restaurant_id,
    IF(o.warehouse_id IS NOT NULL, w.name, r.name) AS source_name,
    o.order_status,
    o.delivery_address_snapshot,
    t.item_count,
    t.total_quantity,
    t.subtotal,
    t.delivery_fee,
    t.applied_discount,
    t.total_amount,
    o.created_at,
    o.updated_at,
    DATE_ADD(o.created_at, INTERVAL 10 MINUTE) AS payment_deadline,
    CASE WHEN o.order_status = 'CREATED'
                 AND SYSDATE() < DATE_ADD(o.created_at, INTERVAL 10 MINUTE)
            THEN TRUE ELSE FALSE END AS is_within_payment_window,
    IF(o.order_status IN ('CREATED', 'CONFIRMED'), TRUE, FALSE) AS is_cancellable
FROM Orders o
INNER JOIN Address a ON a.address_id = o.address_id
INNER JOIN vw_order_totals t ON t.order_id = o.order_id
LEFT JOIN Warehouse w ON w.warehouse_id = o.warehouse_id
LEFT JOIN Restaurant r ON r.restaurant_id = o.restaurant_id;

-- ============================================================
-- 06. Payment Management
-- ============================================================

-- View 11: List payment attempts and derived expected amount per attempt.
-- order_amount is the expected charge, not a sum of successful transactions.
-- Report Payment.amount is derived from immutable order lines, fee and applied discount.
-- Real payment gateway amount/ledger is outside the simulated-payment scope.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_payment_attempts AS
SELECT
    p.payment_id,
    p.order_id,
    a.customer_id,
    p.payment_status,
    p.transaction_reference,
    t.total_amount AS order_amount,
    IF(p.payment_status = 'SUCCESS', t.total_amount, 0.00) AS net_collected_amount,
    p.created_at,
    p.paid_at
FROM Payment p
INNER JOIN Orders o ON o.order_id = p.order_id
INNER JOIN Address a ON a.address_id = o.address_id
INNER JOIN vw_order_totals t ON t.order_id = p.order_id;

-- ============================================================
-- 07. Courier and Delivery Management
-- ============================================================

-- View 12: Derive courier employment type and actual assignment availability.
-- Restaurant-specific assignment eligibility is still checked by the procedure.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_courier_availability AS
SELECT
    c.courier_id,
    c.first_name,
    c.last_name,
    c.vehicle_type,
    c.restaurant_id,
    r.name AS restaurant_name,
    IF(c.restaurant_id IS NULL, 'MARKET', 'RESTAURANT') AS employment_type,
    c.is_active,
    c.is_available,
    d.delivery_id AS active_delivery_id,
    CASE WHEN d.delivery_id IS NOT NULL THEN TRUE ELSE FALSE END AS is_busy,
    IF(c.is_active = TRUE AND c.is_available = TRUE AND d.delivery_id IS NULL, TRUE, FALSE) AS can_be_assigned
FROM Courier c
LEFT JOIN Restaurant r ON r.restaurant_id = c.restaurant_id
LEFT JOIN Delivery d ON d.courier_id = c.courier_id
                    AND d.delivery_status IN ('ASSIGNED', 'PICKED_UP');

-- View 13: List deliveries and their associated orders and historical addresses.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_delivery_details AS
SELECT
    d.delivery_id,
    d.order_id,
    d.courier_id,
    d.delivery_status,
    o.order_status,
    o.warehouse_id,
    o.restaurant_id,
    IF(o.warehouse_id IS NOT NULL, 'MARKET', 'YEMEK') AS order_type,
    o.delivery_address_snapshot,
    d.assigned_at,
    d.picked_up_at,
    d.delivered_at,
    d.estimated_delivery_time,
    CASE WHEN d.delivery_status = 'DELIVERED' THEN
            TIMESTAMPDIFF(SECOND, d.picked_up_at, d.delivered_at) / 60.0
            ELSE NULL END AS pickup_to_delivery_minutes
FROM Delivery d
INNER JOIN Orders o ON o.order_id = d.order_id;

-- ============================================================
-- 08. Campaign Management
-- ============================================================

-- View 14: Derive campaign usage; cancelled orders release their usage slots.
-- NULL remaining_uses means unlimited. End time is exclusive, as in procedures.
-- This view is informational; usage limits must be checked under a campaign lock.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_campaign_usage AS
WITH campaign_rollup AS (
    SELECT
        oc.campaign_id,
        SUM(CASE WHEN o.order_status = 'CREATED' THEN 1 ELSE 0 END) AS reserved_uses,
        SUM(IF(o.order_status NOT IN ('CREATED', 'CANCELLED'), 1, 0)) AS confirmed_uses,
        SUM(IF(o.order_status <> 'CANCELLED', 1, 0)) AS committed_uses
    FROM OrderCampaign oc
    INNER JOIN Orders o ON o.order_id = oc.order_id
    GROUP BY oc.campaign_id
)
SELECT
    c.campaign_id,
    c.campaign_name,
    c.campaign_code,
    c.campaign_type,
    c.discount_type,
    c.discount_value,
    c.minimum_order_amount,
    c.maximum_discount,
    c.start_date,
    c.end_date,
    c.usage_limit,
    c.is_active,
    COALESCE(u.reserved_uses, 0) AS reserved_uses,
    COALESCE(u.confirmed_uses, 0) AS confirmed_uses,
    COALESCE(u.committed_uses, 0) AS committed_uses,
    CASE WHEN c.usage_limit IS NULL THEN NULL
            ELSE GREATEST(0, CAST(c.usage_limit AS SIGNED) - CAST(COALESCE(u.committed_uses, 0) AS SIGNED))
       END AS remaining_uses,
    CASE WHEN c.is_active = TRUE AND SYSDATE() >= c.start_date AND SYSDATE() < c.end_date
                 AND (c.usage_limit IS NULL OR COALESCE(u.committed_uses, 0) < c.usage_limit)
            THEN TRUE ELSE FALSE END AS is_currently_available
FROM Campaign c
LEFT JOIN campaign_rollup u ON u.campaign_id = c.campaign_id;

-- ============================================================
-- 09. Review Management
-- ============================================================

-- View 15: Resolve review ownership and order source without redundant customer IDs.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_review_details AS
SELECT
    rv.review_id,
    rv.order_id,
    a.customer_id,
    IF(o.warehouse_id IS NOT NULL, 'MARKET', 'YEMEK') AS order_type,
    o.warehouse_id,
    o.restaurant_id,
    rv.rating,
    rv.comment,
    rv.created_at
FROM Review rv
INNER JOIN Orders o ON o.order_id = rv.order_id
INNER JOIN Address a ON a.address_id = o.address_id;

-- ============================================================
-- 10. Administrative Reporting
-- ============================================================

-- View 16: Daily order volume and delivered-order value by order creation date/type.
-- Delivered sales are not cash flow: failed deliveries and refunds are excluded.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_daily_order_statistics AS
SELECT
    DATE(created_at) AS order_date,
    order_type,
    COUNT(*) AS order_count,
    SUM(IF(order_status = 'DELIVERED', 1, 0)) AS delivered_order_count,
    SUM(IF(order_status = 'CANCELLED', 1, 0)) AS cancelled_order_count,
    SUM(IF(order_status = 'DELIVERY_FAILED', 1, 0)) AS failed_delivery_order_count,
    SUM(IF(order_status = 'DELIVERED', total_amount, 0.00)) AS delivered_sales_amount
FROM vw_order_summary
GROUP BY DATE(created_at), order_type;

-- View 17: Product popularity and gross item value from delivered orders.
-- Group by product identity, not snapshot name; gross value excludes discounts/fees.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_product_sales AS
SELECT
    'MARKET' AS product_type,
    p.market_product_id AS product_id,
    p.product_name AS product_name,
    COUNT(DISTINCT o.order_id) AS order_count,
    SUM(oi.quantity) AS sold_quantity,
    SUM(oi.quantity * oi.unit_price) AS gross_item_sales
FROM OrderItem oi
INNER JOIN Orders o ON o.order_id = oi.order_id
INNER JOIN MarketProduct p ON p.market_product_id = oi.market_product_id
WHERE o.order_status = 'DELIVERED'
GROUP BY p.market_product_id, p.product_name
UNION ALL
SELECT
    'YEMEK',
    f.food_item_id,
    f.food_name,
    COUNT(DISTINCT o.order_id),
    SUM(oi.quantity),
    SUM(oi.quantity * oi.unit_price)
FROM OrderItem oi
INNER JOIN Orders o ON o.order_id = oi.order_id
INNER JOIN FoodItem f ON f.food_item_id = oi.food_item_id
WHERE o.order_status = 'DELIVERED'
GROUP BY f.food_item_id, f.food_name;

-- View 18: Restaurant order performance, delivered order value and average rating.
-- Both joined datasets have at most one row per order; no line-item multiplication.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_restaurant_performance AS
SELECT
    r.restaurant_id,
    r.name AS restaurant_name,
    COUNT(o.order_id) AS order_count,
    SUM(IF(o.order_status = 'DELIVERED', 1, 0)) AS delivered_order_count,
    SUM(IF(o.order_status = 'CANCELLED', 1, 0)) AS cancelled_order_count,
    SUM(IF(o.order_status = 'DELIVERED', t.total_amount, 0.00)) AS delivered_sales_amount,
    COUNT(rv.review_id) AS review_count,
    ROUND(AVG(rv.rating), 2) AS average_rating
FROM Restaurant r
LEFT JOIN Orders o ON o.restaurant_id = r.restaurant_id
LEFT JOIN vw_order_totals t ON t.order_id = o.order_id
LEFT JOIN Review rv ON rv.order_id = o.order_id
GROUP BY r.restaurant_id, r.name;

-- View 19: Courier delivery counts and average pickup-to-delivery time.
-- Failure counts include assigned couriers only; unassigned failures appear in view 13.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_courier_performance AS
SELECT
    c.courier_id,
    c.first_name,
    c.last_name,
    COUNT(d.delivery_id) AS delivery_count,
    SUM(IF(d.delivery_status = 'DELIVERED', 1, 0)) AS delivered_count,
    SUM(IF(d.delivery_status = 'FAILED', 1, 0)) AS failed_count,
    SUM(IF(d.delivery_status IN ('ASSIGNED', 'PICKED_UP'), 1, 0)) AS active_count,
    ROUND(AVG(CASE WHEN d.delivery_status = 'DELIVERED' THEN
           TIMESTAMPDIFF(SECOND, d.picked_up_at, d.delivered_at) / 60.0 ELSE NULL END), 2)
           AS average_pickup_to_delivery_minutes
FROM Courier c
LEFT JOIN Delivery d ON d.courier_id = c.courier_id
GROUP BY c.courier_id, c.first_name, c.last_name;

-- View 20: Single-row dashboard counts, without multiplying independent tables.
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_admin_dashboard AS
WITH customer_stats AS (
    SELECT
        COUNT(*) AS customer_count,
        COUNT(IF(is_active = TRUE, 1, NULL)) AS active_customer_count
    FROM Customer
), restaurant_stats AS (
    SELECT
        COUNT(*) AS restaurant_count,
        COUNT(IF(is_active = TRUE AND is_open = TRUE, 1, NULL)) AS open_restaurant_count
    FROM Restaurant
), order_stats AS (
    SELECT
        COUNT(*) AS order_count,
        COUNT(IF(order_status = 'DELIVERED', 1, NULL)) AS delivered_order_count,
        COUNT(IF(order_status = 'CREATED', 1, NULL)) AS unpaid_order_count
    FROM Orders
), delivery_stats AS (
    SELECT
        COUNT(IF(delivery_status IN ('ASSIGNED', 'PICKED_UP'), 1, NULL)) AS active_delivery_count,
        COUNT(IF(delivery_status = 'FAILED', 1, NULL)) AS failed_delivery_count
    FROM Delivery
)
SELECT
    c.customer_count,
    c.active_customer_count,
    r.restaurant_count,
    r.open_restaurant_count,
    o.order_count,
    o.delivered_order_count,
    o.unpaid_order_count,
    d.active_delivery_count,
    d.failed_delivery_count
FROM customer_stats c
CROSS JOIN restaurant_stats r
CROSS JOIN order_stats o
CROSS JOIN delivery_stats d;

-- ============================================================
-- Verification (read-only)
-- ============================================================
SELECT
    COUNT(*) AS view_count
FROM information_schema.views
WHERE table_schema = 'order_management';

-- Expected count: 20, assuming no unrelated views already exist.
-- Example queries (run individually after loading data):
-- SELECT * FROM vw_cart_totals WHERE customer_id = 1;
-- SELECT * FROM vw_order_summary WHERE customer_id = 1 ORDER BY created_at DESC;
-- SELECT * FROM vw_courier_availability WHERE can_be_assigned = TRUE;
-- SELECT * FROM vw_product_sales ORDER BY sold_quantity DESC LIMIT 10;
-- SELECT * FROM vw_admin_dashboard;
