-- 12 | Read-only data audits: every violation_count should be zero.
USE order_management;
SELECT 'K1 duplicate default' AS rule_name, COUNT(*) AS violation_count FROM (
    SELECT customer_id FROM Address WHERE is_default GROUP BY customer_id HAVING COUNT(*)>1
) q
UNION ALL SELECT 'K2 duplicate warehouse-product',COUNT(*) FROM (
    SELECT warehouse_id,market_product_id FROM Inventory GROUP BY warehouse_id,market_product_id HAVING COUNT(*)>1
) q
UNION ALL SELECT 'K3 invalid reservation',COUNT(*) FROM Inventory WHERE reserved_quantity>quantity
UNION ALL SELECT 'K3 reservations versus CREATED orders',COUNT(*) FROM Inventory i LEFT JOIN (
    SELECT o.warehouse_id,oi.market_product_id,SUM(oi.quantity) qty
    FROM Orders o JOIN OrderItem oi ON oi.order_id=o.order_id WHERE o.order_status='CREATED' AND o.warehouse_id IS NOT NULL
    GROUP BY o.warehouse_id,oi.market_product_id
) q ON q.warehouse_id=i.warehouse_id AND q.market_product_id=i.market_product_id WHERE i.reserved_quantity<>COALESCE(q.qty,0)
UNION ALL SELECT 'K4 invalid menu relationships',COUNT(*) FROM FoodItem f LEFT JOIN Restaurant r ON r.restaurant_id=f.restaurant_id LEFT JOIN FoodCategory c ON c.food_category_id=f.food_category_id WHERE r.restaurant_id IS NULL OR c.food_category_id IS NULL
UNION ALL SELECT 'K5 duplicate cart type',COUNT(*) FROM (
    SELECT customer_id,cart_type FROM Cart GROUP BY customer_id,cart_type HAVING COUNT(*)>1
) q
UNION ALL SELECT 'K6 invalid order source',COUNT(*) FROM Orders WHERE (warehouse_id IS NULL)=(restaurant_id IS NULL)
UNION ALL SELECT 'K6 invalid cart item source',COUNT(*) FROM CartItem ci JOIN Cart c ON c.cart_id=ci.cart_id
    LEFT JOIN Inventory i ON i.warehouse_id=c.warehouse_id AND i.market_product_id=ci.market_product_id
    LEFT JOIN FoodItem f ON f.food_item_id=ci.food_item_id AND f.restaurant_id=c.restaurant_id
    WHERE (c.cart_type='MARKET' AND (ci.food_item_id IS NOT NULL OR i.inventory_id IS NULL)) OR (c.cart_type='YEMEK' AND (ci.market_product_id IS NOT NULL OR f.food_item_id IS NULL))
UNION ALL SELECT 'K7 empty orders',COUNT(*) FROM Orders o WHERE NOT EXISTS (SELECT 1 FROM OrderItem i WHERE i.order_id=o.order_id)
UNION ALL SELECT 'K7 invalid order item source',COUNT(*) FROM OrderItem oi JOIN Orders o ON o.order_id=oi.order_id
    LEFT JOIN Inventory i ON i.warehouse_id=o.warehouse_id AND i.market_product_id=oi.market_product_id
    LEFT JOIN FoodItem f ON f.food_item_id=oi.food_item_id AND f.restaurant_id=o.restaurant_id
    WHERE (o.warehouse_id IS NOT NULL AND (oi.food_item_id IS NOT NULL OR i.inventory_id IS NULL)) OR (o.restaurant_id IS NOT NULL AND (oi.market_product_id IS NOT NULL OR f.food_item_id IS NULL))
UNION ALL SELECT 'K8 multiple charges incl refunds',COUNT(*) FROM (
    SELECT order_id FROM Payment WHERE payment_status IN ('SUCCESS','REFUNDED') GROUP BY order_id HAVING COUNT(*)>1
) q
UNION ALL SELECT 'K8 confirmed/advanced without success',COUNT(*) FROM Orders o WHERE o.order_status NOT IN ('CREATED','CANCELLED') AND NOT EXISTS (SELECT 1 FROM Payment p WHERE p.order_id=o.order_id AND p.payment_status='SUCCESS')
UNION ALL SELECT 'K8 cancelled with open payment',COUNT(*) FROM Orders o JOIN Payment p ON p.order_id=o.order_id WHERE o.order_status='CANCELLED' AND p.payment_status IN ('PENDING','SUCCESS')
UNION ALL SELECT 'K9 late successful charge',COUNT(*) FROM Payment p JOIN Orders o ON o.order_id=p.order_id WHERE p.payment_status IN ('SUCCESS','REFUNDED') AND (p.paid_at<o.created_at OR p.paid_at>=o.created_at+INTERVAL 10 MINUTE)
UNION ALL SELECT 'K9 expired open order (scheduler lag possible)',COUNT(*) FROM Orders WHERE order_status='CREATED' AND created_at<=SYSDATE()-INTERVAL 11 MINUTE
UNION ALL SELECT 'K10 duplicate applied campaign',COUNT(*) FROM (SELECT order_id FROM OrderCampaign GROUP BY order_id HAVING COUNT(*)>1) q
UNION ALL SELECT 'K10 usage limit exceeded (current limit)',COUNT(*) FROM Campaign c JOIN (
    SELECT oc.campaign_id,COUNT(*) uses FROM OrderCampaign oc JOIN Orders o ON o.order_id=oc.order_id WHERE o.order_status<>'CANCELLED' GROUP BY oc.campaign_id
) q ON q.campaign_id=c.campaign_id WHERE c.usage_limit IS NOT NULL AND q.uses>c.usage_limit
UNION ALL SELECT 'K10 discount exceeds historical subtotal',COUNT(*) FROM OrderCampaign oc JOIN vw_order_totals t ON t.order_id=oc.order_id WHERE oc.applied_discount>t.subtotal
UNION ALL SELECT 'K11 multiple deliveries per order',COUNT(*) FROM (SELECT order_id FROM Delivery GROUP BY order_id HAVING COUNT(*)>1) q
UNION ALL SELECT 'K11 multiple active courier deliveries',COUNT(*) FROM (SELECT courier_id FROM Delivery WHERE delivery_status IN ('ASSIGNED','PICKED_UP') GROUP BY courier_id HAVING COUNT(*)>1) q
UNION ALL SELECT 'K11 inconsistent delivery status',COUNT(*) FROM Delivery d JOIN Orders o ON o.order_id=d.order_id WHERE o.order_status<>CASE d.delivery_status WHEN 'WAITING' THEN 'READY' WHEN 'ASSIGNED' THEN 'READY' WHEN 'PICKED_UP' THEN 'ON_THE_WAY' WHEN 'DELIVERED' THEN 'DELIVERED' WHEN 'FAILED' THEN 'DELIVERY_FAILED' END
UNION ALL SELECT 'K11 missing required delivery',COUNT(*) FROM Orders o WHERE o.order_status IN ('READY','ON_THE_WAY','DELIVERED','DELIVERY_FAILED') AND NOT EXISTS (SELECT 1 FROM Delivery d WHERE d.order_id=o.order_id)
UNION ALL SELECT 'K12 invalid history transition',COUNT(*) FROM OrderStatusHistory h WHERE NOT (CASE WHEN h.old_status IS NULL THEN h.new_status='CREATED' WHEN h.old_status='CREATED' THEN h.new_status IN ('CONFIRMED','CANCELLED') WHEN h.old_status='CONFIRMED' THEN h.new_status IN ('PREPARING','CANCELLED') WHEN h.old_status='PREPARING' THEN h.new_status='READY' WHEN h.old_status='READY' THEN h.new_status IN ('ON_THE_WAY','DELIVERY_FAILED') WHEN h.old_status='ON_THE_WAY' THEN h.new_status IN ('DELIVERED','DELIVERY_FAILED') ELSE FALSE END)
UNION ALL SELECT 'History missing or final status mismatch',COUNT(*) FROM Orders o LEFT JOIN (
    SELECT order_id,MAX(history_id) last_id FROM OrderStatusHistory GROUP BY order_id
) q ON q.order_id=o.order_id LEFT JOIN OrderStatusHistory h ON h.history_id=q.last_id WHERE h.history_id IS NULL OR h.new_status<>o.order_status
UNION ALL SELECT 'History chain continuity',COUNT(*) FROM (
    SELECT order_id,old_status,new_status,changed_at,LAG(new_status) OVER(PARTITION BY order_id ORDER BY history_id) prior_status,
        LAG(changed_at) OVER(PARTITION BY order_id ORDER BY history_id) prior_time FROM OrderStatusHistory
) q WHERE NOT (old_status<=>prior_status) OR changed_at<prior_time
UNION ALL SELECT 'K13 undelivered review',COUNT(*) FROM Review r JOIN Orders o ON o.order_id=r.order_id WHERE o.order_status<>'DELIVERED';

-- Exact data sizes (not information_schema estimates).
SELECT 'Customer' table_name,COUNT(*) row_count FROM Customer
UNION ALL SELECT 'MarketProduct',COUNT(*) FROM MarketProduct
UNION ALL SELECT 'FoodItem',COUNT(*) FROM FoodItem
UNION ALL SELECT 'Orders',COUNT(*) FROM Orders
UNION ALL SELECT 'OrderItem',COUNT(*) FROM OrderItem
UNION ALL SELECT 'Payment',COUNT(*) FROM Payment
UNION ALL SELECT 'Delivery',COUNT(*) FROM Delivery
UNION ALL SELECT 'OrderStatusHistory',COUNT(*) FROM OrderStatusHistory;
