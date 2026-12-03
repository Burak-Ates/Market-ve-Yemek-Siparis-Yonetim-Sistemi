-- 07 | Candidate secondary indexes. Run ONCE after 08 baseline capture.
USE order_management;
CREATE INDEX idx_orders_status_date ON Orders (order_status, created_at, order_id);
CREATE INDEX idx_orders_address_date ON Orders (address_id, created_at);
CREATE INDEX idx_orders_restaurant_date ON Orders (restaurant_id, created_at);
CREATE INDEX idx_delivery_courier_status ON Delivery (courier_id, delivery_status);
CREATE INDEX idx_payment_order_status ON Payment (order_id, payment_status);
CREATE INDEX idx_history_order_date ON OrderStatusHistory (order_id, changed_at);
ANALYZE TABLE Orders, Delivery, Payment, OrderStatusHistory;
-- Only for an intentional comparison reset (not on a production system):
-- DROP INDEX idx_orders_status_date ON Orders;
-- DROP INDEX idx_orders_address_date ON Orders;
-- DROP INDEX idx_orders_restaurant_date ON Orders;
-- DROP INDEX idx_delivery_courier_status ON Delivery;
-- DROP INDEX idx_payment_order_status ON Payment;
-- DROP INDEX idx_history_order_date ON OrderStatusHistory;
