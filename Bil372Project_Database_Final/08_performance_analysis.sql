-- 08 | Run twice: before 07, then after 07. Same data and session parameters.
USE order_management;
-- Fixed range relative to latest imported order, not wall clock.
SET @end_date = (SELECT MAX(created_at) FROM Orders);
SET @from_date = DATE_SUB(@end_date, INTERVAL 7 DAY);
SET @address_id = (SELECT MIN(address_id) FROM Orders);
SET @restaurant_id = (SELECT MIN(restaurant_id) FROM Orders);
SET @courier_id = (SELECT MIN(courier_id) FROM Delivery);
SET @order_id = (SELECT MIN(order_id) FROM Orders);
SHOW INDEX FROM Orders;
SHOW INDEX FROM Delivery;
SHOW INDEX FROM Payment;
SHOW INDEX FROM OrderStatusHistory;

EXPLAIN FORMAT=JSON SELECT order_id, created_at FROM Orders
WHERE order_status = 'DELIVERED' AND created_at >= @from_date AND created_at <= @end_date;
EXPLAIN ANALYZE SELECT order_id, created_at FROM Orders
WHERE order_status = 'DELIVERED' AND created_at >= @from_date AND created_at <= @end_date;

EXPLAIN FORMAT=JSON SELECT order_id, order_status, created_at FROM Orders
WHERE address_id = @address_id AND created_at <= @end_date ORDER BY created_at DESC LIMIT 20;
EXPLAIN ANALYZE SELECT order_id, order_status, created_at FROM Orders
WHERE address_id = @address_id AND created_at <= @end_date ORDER BY created_at DESC LIMIT 20;

EXPLAIN FORMAT=JSON SELECT order_id, created_at, order_status FROM Orders
WHERE restaurant_id = @restaurant_id AND created_at >= @from_date AND created_at <= @end_date;
EXPLAIN ANALYZE SELECT order_id, created_at, order_status FROM Orders
WHERE restaurant_id = @restaurant_id AND created_at >= @from_date AND created_at <= @end_date;

EXPLAIN FORMAT=JSON SELECT delivery_id, delivery_status FROM Delivery
WHERE courier_id = @courier_id AND delivery_status IN ('ASSIGNED','PICKED_UP');
EXPLAIN ANALYZE SELECT delivery_id, delivery_status FROM Delivery
WHERE courier_id = @courier_id AND delivery_status IN ('ASSIGNED','PICKED_UP');

EXPLAIN FORMAT=JSON SELECT payment_id FROM Payment
WHERE order_id = @order_id AND payment_status = 'SUCCESS';
EXPLAIN ANALYZE SELECT payment_id FROM Payment
WHERE order_id = @order_id AND payment_status = 'SUCCESS';

EXPLAIN FORMAT=JSON SELECT history_id, new_status, changed_at FROM OrderStatusHistory
WHERE order_id = @order_id ORDER BY changed_at;
EXPLAIN ANALYZE SELECT history_id, new_status, changed_at FROM OrderStatusHistory
WHERE order_id = @order_id ORDER BY changed_at;
-- Record selected key, access type, estimated cost, actual rows/loops and time.
-- Repeat each run >= 3 times; compare medians, note cache, do not invent speedups.
