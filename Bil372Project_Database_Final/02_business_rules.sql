/*
 * BIL372 | Market and Food Order Management
 * Business rule triggers
 * Null-safe identity checks, explicit state machines and history guards.
 * Target: MySQL 8.0
 */

-- SET SESSION for strict mode
USE order_management;
SET SESSION sql_mode = CASE
    WHEN FIND_IN_SET('STRICT_TRANS_TABLES', @@SESSION.sql_mode) > 0
      OR FIND_IN_SET('STRICT_ALL_TABLES', @@SESSION.sql_mode) > 0
        THEN @@SESSION.sql_mode
    ELSE CONCAT_WS(',', NULLIF(@@SESSION.sql_mode, ''), 'STRICT_TRANS_TABLES')
END;

DELIMITER $$

-- ============================================================
-- 01. Address Management
-- ============================================================

-- Trigger 01: Prevent changes to address identity or customer ownership.
DROP TRIGGER IF EXISTS trg_protect_address_identity$$
CREATE TRIGGER trg_protect_address_identity
BEFORE UPDATE ON Address
FOR EACH ROW
BEGIN
    IF NOT (OLD.address_id <=> NEW.address_id AND OLD.customer_id <=> NEW.customer_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Address identity or ownership cannot be changed.';
    END IF;
END$$

-- Trigger 02: Require soft deletion of addresses.
DROP TRIGGER IF EXISTS trg_prevent_address_deletion$$
CREATE TRIGGER trg_prevent_address_deletion
BEFORE DELETE ON Address
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Deactivate the address instead of deleting it.';
END$$

-- ============================================================
-- 02. Review Management
-- ============================================================

-- Trigger 03: Allow reviews only for delivered orders.
DROP TRIGGER IF EXISTS trg_require_delivered_order_for_review$$
CREATE TRIGGER trg_require_delivered_order_for_review
BEFORE INSERT ON Review
FOR EACH ROW
BEGIN
    IF (
        SELECT 1
        FROM Orders
        WHERE order_id = NEW.order_id
        AND order_status = 'DELIVERED'
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only delivered orders can be reviewed.';
    END IF;
END$$

-- Trigger 04: Protect review identity and require a delivered order.
DROP TRIGGER IF EXISTS trg_validate_review_update$$
CREATE TRIGGER trg_validate_review_update
BEFORE UPDATE ON Review
FOR EACH ROW
BEGIN
    IF NOT (OLD.review_id <=> NEW.review_id
        AND OLD.order_id <=> NEW.order_id
        AND OLD.created_at <=> NEW.created_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Review identity cannot be changed.';
    END IF;
    IF (
        SELECT 1
        FROM Orders
        WHERE order_id = NEW.order_id
        AND order_status = 'DELIVERED'
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only delivered orders can be reviewed.';
    END IF;
END$$

-- ============================================================
-- 03. Order Status History Protection
-- ============================================================

-- Trigger 05: Keep order status history append-only.
DROP TRIGGER IF EXISTS trg_prevent_history_updates$$
CREATE TRIGGER trg_prevent_history_updates
BEFORE UPDATE ON OrderStatusHistory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Order status history cannot be updated.';
END$$

-- Trigger 06: Prevent deletion of order status history.
DROP TRIGGER IF EXISTS trg_prevent_history_deletion$$
CREATE TRIGGER trg_prevent_history_deletion
BEFORE DELETE ON OrderStatusHistory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Order status history cannot be deleted.';
END$$

-- ============================================================
-- 04. Category Management - Market
-- ============================================================

-- Trigger 07: Reject a market category that is its own parent.
DROP TRIGGER IF EXISTS trg_prevent_market_category_self_parent$$
CREATE TRIGGER trg_prevent_market_category_self_parent
AFTER INSERT ON MarketCategory
FOR EACH ROW
BEGIN
    IF NEW.parent_category_id = NEW.market_category_id THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'A category cannot be its own parent.';
    END IF;
END$$

-- Trigger 08: Protect category identity and prevent hierarchy cycles.
DROP TRIGGER IF EXISTS trg_prevent_market_category_cycles$$
CREATE TRIGGER trg_prevent_market_category_cycles
BEFORE UPDATE ON MarketCategory
FOR EACH ROW
BEGIN
    DECLARE v_parent_id BIGINT UNSIGNED;
    DECLARE v_seen LONGTEXT DEFAULT '[]';
    IF NOT (OLD.market_category_id <=> NEW.market_category_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Category ID cannot be changed.';
    END IF;
    SET v_parent_id = NEW.parent_category_id;
    parent_walk: LOOP
        IF v_parent_id IS NULL THEN
            LEAVE parent_walk;
        END IF;
        IF v_parent_id = NEW.market_category_id
            OR JSON_CONTAINS(v_seen, CAST(v_parent_id AS JSON)) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Category cycle detected.';
        END IF;
        SET v_seen = JSON_ARRAY_APPEND(v_seen, '$', v_parent_id);
        SET v_parent_id = (SELECT parent_category_id FROM MarketCategory WHERE market_category_id = v_parent_id);
    END LOOP parent_walk;
END$$

-- ============================================================
-- 05. Category Management - Food
-- ============================================================

-- Trigger 09: Reject a food category that is its own parent.
DROP TRIGGER IF EXISTS trg_prevent_food_category_self_parent$$
CREATE TRIGGER trg_prevent_food_category_self_parent
AFTER INSERT ON FoodCategory
FOR EACH ROW
BEGIN
    IF NEW.parent_category_id = NEW.food_category_id THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'A category cannot be its own parent.';
    END IF;
END$$

-- Trigger 10: Protect category identity and prevent hierarchy cycles.
DROP TRIGGER IF EXISTS trg_prevent_food_category_cycles$$
CREATE TRIGGER trg_prevent_food_category_cycles
BEFORE UPDATE ON FoodCategory
FOR EACH ROW
BEGIN
    DECLARE v_parent_id BIGINT UNSIGNED;
    DECLARE v_seen LONGTEXT DEFAULT '[]';
    IF NOT (OLD.food_category_id <=> NEW.food_category_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Category ID cannot be changed.';
    END IF;
    SET v_parent_id = NEW.parent_category_id;
    parent_walk: LOOP
        IF v_parent_id IS NULL THEN
            LEAVE parent_walk;
        END IF;
        IF v_parent_id = NEW.food_category_id OR JSON_CONTAINS(v_seen, CAST(v_parent_id AS JSON)) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Category cycle detected.';
        END IF;
        SET v_seen = JSON_ARRAY_APPEND(v_seen, '$', v_parent_id);
        SET v_parent_id = (SELECT parent_category_id FROM FoodCategory WHERE food_category_id = v_parent_id);
    END LOOP parent_walk;
END$$

-- ============================================================
-- 06. Cart Management
-- ============================================================

-- Trigger 11: Validate cart type and warehouse or restaurant membership on insert.
DROP TRIGGER IF EXISTS trg_validate_new_cart_item_source$$
CREATE TRIGGER trg_validate_new_cart_item_source
BEFORE INSERT ON CartItem
FOR EACH ROW
BEGIN
    IF NEW.market_product_id IS NOT NULL THEN
        IF (SELECT 1 FROM Cart c
            JOIN Inventory i ON i.warehouse_id = c.warehouse_id
            WHERE c.cart_id = NEW.cart_id AND c.cart_type = 'MARKET'
            AND i.market_product_id = NEW.market_product_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid market product or warehouse.';
        END IF;
    ELSEIF NEW.food_item_id IS NOT NULL THEN
        IF (SELECT 1 FROM Cart c
            JOIN FoodItem f ON f.restaurant_id = c.restaurant_id
            WHERE c.cart_id = NEW.cart_id AND c.cart_type = 'YEMEK' AND f.food_item_id = NEW.food_item_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid food item or restaurant.';
        END IF;
    END IF;
END$$

-- Trigger 12: Validate cart type and warehouse or restaurant membership on update.
DROP TRIGGER IF EXISTS trg_validate_updated_cart_item_source$$
CREATE TRIGGER trg_validate_updated_cart_item_source
BEFORE UPDATE ON CartItem
FOR EACH ROW
BEGIN
    IF NEW.market_product_id IS NOT NULL THEN
        IF (SELECT 1 FROM Cart c
            JOIN Inventory i ON i.warehouse_id = c.warehouse_id
            WHERE c.cart_id = NEW.cart_id AND c.cart_type = 'MARKET'
            AND i.market_product_id = NEW.market_product_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid market product or warehouse.';
        END IF;
    ELSEIF NEW.food_item_id IS NOT NULL THEN
        IF (SELECT 1 FROM Cart c
            JOIN FoodItem f ON f.restaurant_id = c.restaurant_id
            WHERE c.cart_id = NEW.cart_id AND c.cart_type = 'YEMEK' AND f.food_item_id = NEW.food_item_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid food item or restaurant.';
        END IF;
    END IF;
END$$

-- Trigger 13: Protect cart identity and prevent source changes while items exist.
DROP TRIGGER IF EXISTS trg_protect_cart_identity_and_source$$
CREATE TRIGGER trg_protect_cart_identity_and_source
BEFORE UPDATE ON Cart
FOR EACH ROW
BEGIN
    IF NOT (OLD.cart_id <=> NEW.cart_id
        AND OLD.customer_id <=> NEW.customer_id
        AND OLD.created_at <=> NEW.created_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart identity cannot be changed.';
    END IF;
    IF (NOT (OLD.warehouse_id <=> NEW.warehouse_id
        AND OLD.restaurant_id <=> NEW.restaurant_id))
        AND (
        SELECT 1
        FROM CartItem
        WHERE cart_id = OLD.cart_id
        LIMIT 1) IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Clear the cart before changing its source.';
    END IF;
END$$

-- ============================================================
-- 07. Inventory and Food Item Protection
-- ============================================================

-- Trigger 14: Prevent changing inventory identity, warehouse or product.
DROP TRIGGER IF EXISTS trg_protect_inventory_identity$$
CREATE TRIGGER trg_protect_inventory_identity
BEFORE UPDATE ON Inventory
FOR EACH ROW
BEGIN
    IF NOT (OLD.inventory_id <=> NEW.inventory_id
        AND OLD.warehouse_id <=> NEW.warehouse_id
        AND OLD.market_product_id <=> NEW.market_product_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Inventory identity cannot be changed.';
    END IF;
END$$

-- Trigger 15: Preserve inventory rows.
DROP TRIGGER IF EXISTS trg_prevent_inventory_deletion$$
CREATE TRIGGER trg_prevent_inventory_deletion
BEFORE DELETE ON Inventory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Inventory rows cannot be deleted.';
END$$

-- Trigger 16: Prevent moving a food item to another restaurant or changing its ID.
DROP TRIGGER IF EXISTS trg_protect_food_item_identity_and_restaurant$$
CREATE TRIGGER trg_protect_food_item_identity_and_restaurant
BEFORE UPDATE ON FoodItem
FOR EACH ROW
BEGIN
    IF NOT (OLD.food_item_id <=> NEW.food_item_id AND OLD.restaurant_id <=> NEW.restaurant_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Food item identity or restaurant cannot be changed.';
    END IF;
END$$

-- ============================================================
-- 08. Order Management and Automatic History
-- ============================================================

-- Trigger 17: Require new orders to start in CREATED status.
DROP TRIGGER IF EXISTS trg_require_created_order_status$$
CREATE TRIGGER trg_require_created_order_status
BEFORE INSERT ON Orders
FOR EACH ROW
BEGIN
    IF NEW.order_status <> 'CREATED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'New orders must start as CREATED.';
    END IF;
END$$

-- Trigger 18: Protect order snapshots and validate status, payment and delivery consistency.
DROP TRIGGER IF EXISTS trg_validate_order_transition_and_snapshot$$
CREATE TRIGGER trg_validate_order_transition_and_snapshot
BEFORE UPDATE ON Orders
FOR EACH ROW
BEGIN
    IF NOT (OLD.order_id <=> NEW.order_id
        AND OLD.address_id <=> NEW.address_id
        AND OLD.warehouse_id <=> NEW.warehouse_id
        AND OLD.restaurant_id <=> NEW.restaurant_id
        AND OLD.delivery_fee <=> NEW.delivery_fee
        AND OLD.delivery_address_snapshot <=> NEW.delivery_address_snapshot
        AND OLD.created_at <=> NEW.created_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Historical order details cannot be changed.';
    END IF;
    IF OLD.order_status <> NEW.order_status THEN
        IF NOT (CASE OLD.order_status
            WHEN 'CREATED' THEN NEW.order_status IN ('CONFIRMED', 'CANCELLED')
            WHEN 'CONFIRMED' THEN NEW.order_status IN ('PREPARING', 'CANCELLED')
            WHEN 'PREPARING' THEN NEW.order_status IN ('READY')
            WHEN 'READY' THEN NEW.order_status IN ('ON_THE_WAY', 'DELIVERY_FAILED')
            WHEN 'ON_THE_WAY' THEN NEW.order_status IN ('DELIVERED', 'DELIVERY_FAILED')
            ELSE FALSE
        END) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid order status transition.';
        END IF;
        IF NEW.order_status = 'CONFIRMED' AND (
            (SELECT 1 FROM OrderItem WHERE order_id = OLD.order_id LIMIT 1) IS NULL
            OR (SELECT 1 FROM Payment WHERE order_id = OLD.order_id AND payment_status = 'SUCCESS' LIMIT 1) IS NULL
            ) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Confirmation requires items and successful payment.';
        END IF;
        IF NEW.order_status = 'CANCELLED'
            AND (
            SELECT 1
            FROM Payment
            WHERE order_id = OLD.order_id
            AND payment_status IN ('SUCCESS', 'PENDING')
            LIMIT 1) IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Resolve payments before cancelling the order.';
        END IF;
        IF NEW.order_status IN ('ON_THE_WAY', 'DELIVERED', 'DELIVERY_FAILED')
            AND (
            SELECT 1
            FROM Delivery
            WHERE order_id = OLD.order_id
            AND delivery_status = CASE NEW.order_status
            WHEN 'ON_THE_WAY' THEN 'PICKED_UP' WHEN 'DELIVERED' THEN 'DELIVERED' ELSE 'FAILED' END LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Order status must match delivery status.';
        END IF;
    END IF;
END$$

-- Trigger 19: Preserve historical orders.
DROP TRIGGER IF EXISTS trg_prevent_order_deletion$$
CREATE TRIGGER trg_prevent_order_deletion
BEFORE DELETE ON Orders
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Orders cannot be deleted.';
END$$

-- Trigger 20: Automatically record the initial CREATED status.
DROP TRIGGER IF EXISTS trg_log_order_creation$$
CREATE TRIGGER trg_log_order_creation
AFTER INSERT ON Orders
FOR EACH ROW
BEGIN
    INSERT INTO OrderStatusHistory SET
            order_id = NEW.order_id,
            old_status = NULL,
            new_status = 'CREATED',
            changed_at = NEW.created_at;
END$$

-- Trigger 21: Automatically append a history record on status changes.
DROP TRIGGER IF EXISTS trg_log_order_status_change$$
CREATE TRIGGER trg_log_order_status_change
AFTER UPDATE ON Orders
FOR EACH ROW
BEGIN
    IF OLD.order_status <> NEW.order_status THEN
        INSERT INTO OrderStatusHistory SET
            order_id = NEW.order_id,
            old_status = OLD.order_status,
            new_status = NEW.order_status,
            changed_at = SYSDATE();
    END IF;
END$$

-- ============================================================
-- 09. Order Item Protection
-- ============================================================

-- Trigger 22: Require a CREATED order and validate item source.
DROP TRIGGER IF EXISTS trg_validate_new_order_item$$
CREATE TRIGGER trg_validate_new_order_item
BEFORE INSERT ON OrderItem
FOR EACH ROW
BEGIN
    IF (
        SELECT 1
        FROM Orders
        WHERE order_id = NEW.order_id
        AND order_status = 'CREATED'
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order items require a CREATED order.';
    END IF;
    IF NEW.market_product_id IS NOT NULL THEN
        IF (SELECT 1 FROM Orders c
            JOIN Inventory i ON i.warehouse_id = c.warehouse_id
            WHERE c.order_id = NEW.order_id AND c.warehouse_id IS NOT NULL
            AND i.market_product_id = NEW.market_product_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid market product or warehouse.';
        END IF;
    ELSEIF NEW.food_item_id IS NOT NULL THEN
        IF (SELECT 1 FROM Orders c
            JOIN FoodItem f ON f.restaurant_id = c.restaurant_id
            WHERE c.order_id = NEW.order_id AND c.restaurant_id IS NOT NULL AND f.food_item_id = NEW.food_item_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid food item or restaurant.';
        END IF;
    END IF;
END$$

-- Trigger 23: Protect historical product, quantity and price snapshots.
DROP TRIGGER IF EXISTS trg_prevent_order_item_updates$$
CREATE TRIGGER trg_prevent_order_item_updates
BEFORE UPDATE ON OrderItem
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Historical order items cannot be changed.';
END$$

-- Trigger 24: Preserve historical order items.
DROP TRIGGER IF EXISTS trg_prevent_order_item_deletion$$
CREATE TRIGGER trg_prevent_order_item_deletion
BEFORE DELETE ON OrderItem
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Historical order items cannot be deleted.';
END$$

-- ============================================================
-- 10. Payment Management
-- ============================================================

-- Trigger 25: Require a PENDING attempt for an eligible unpaid order.
DROP TRIGGER IF EXISTS trg_validate_new_payment_attempt$$
CREATE TRIGGER trg_validate_new_payment_attempt
BEFORE INSERT ON Payment
FOR EACH ROW
BEGIN
    IF NEW.payment_status <> 'PENDING' OR NEW.paid_at IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'New payments must start as PENDING.';
    END IF;
    IF (
        SELECT 1
        FROM Orders
        WHERE order_id = NEW.order_id
        AND order_status = 'CREATED'
        AND NEW.created_at >= created_at
        AND SYSDATE() < DATE_ADD(created_at, INTERVAL 10 MINUTE)
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order is not eligible for payment.';
    END IF;
END$$

-- Trigger 26: Validate payment state, deadline, refund and immutable payment details.
DROP TRIGGER IF EXISTS trg_validate_payment_transition_and_deadline$$
CREATE TRIGGER trg_validate_payment_transition_and_deadline
BEFORE UPDATE ON Payment
FOR EACH ROW
BEGIN
    IF NOT (OLD.payment_id <=> NEW.payment_id
        AND OLD.order_id <=> NEW.order_id
        AND OLD.created_at <=> NEW.created_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Payment identity cannot be changed.';
    END IF;
    IF OLD.payment_status <> NEW.payment_status THEN
        IF NOT (CASE OLD.payment_status
            WHEN 'PENDING' THEN NEW.payment_status IN ('SUCCESS', 'FAILED')
            WHEN 'SUCCESS' THEN NEW.payment_status IN ('REFUNDED')
            ELSE FALSE
        END) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid payment status transition.';
        END IF;
        IF NEW.payment_status = 'SUCCESS'
            AND (
            SELECT 1
            FROM Orders
            WHERE order_id = OLD.order_id
            AND order_status = 'CREATED'
            AND NEW.paid_at >= created_at AND NEW.paid_at < DATE_ADD(created_at, INTERVAL 10 MINUTE)
            AND SYSDATE() < DATE_ADD(created_at, INTERVAL 10 MINUTE) LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Payment deadline exceeded or order is invalid.';
        END IF;
        IF NEW.payment_status = 'REFUNDED'
            AND (
            SELECT 1
            FROM Orders
            WHERE order_id = OLD.order_id
            AND order_status = 'CONFIRMED'
            LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Only confirmed orders can be refunded before preparation.';
        END IF;
    END IF;
    IF OLD.payment_status <> 'PENDING'
        AND (NOT (OLD.paid_at <=> NEW.paid_at
        AND OLD.transaction_reference <=> NEW.transaction_reference)) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Final payment details cannot be changed.';
    END IF;
END$$

-- Trigger 27: Preserve payment attempt history.
DROP TRIGGER IF EXISTS trg_prevent_payment_deletion$$
CREATE TRIGGER trg_prevent_payment_deletion
BEFORE DELETE ON Payment
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Payment history cannot be deleted.';
END$$

-- ============================================================
-- 11. Courier and Delivery Management
-- ============================================================

-- Trigger 28: Protect courier identity and restrict changes during active deliveries.
DROP TRIGGER IF EXISTS trg_protect_courier_with_active_delivery$$
CREATE TRIGGER trg_protect_courier_with_active_delivery
BEFORE UPDATE ON Courier
FOR EACH ROW
BEGIN
    IF NOT (OLD.courier_id <=> NEW.courier_id AND OLD.created_at <=> NEW.created_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Courier identity cannot be changed.';
    END IF;
    IF (NEW.is_active = FALSE
        OR NOT (NEW.restaurant_id <=> OLD.restaurant_id))
        AND (
        SELECT 1
        FROM Delivery
        WHERE courier_id = OLD.courier_id
        AND delivery_status IN ('ASSIGNED', 'PICKED_UP')
        LIMIT 1) IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Courier has an active delivery.';
    END IF;
END$$

-- Trigger 29: Require new deliveries to start WAITING for READY orders.
DROP TRIGGER IF EXISTS trg_require_waiting_delivery_for_ready_order$$
CREATE TRIGGER trg_require_waiting_delivery_for_ready_order
BEFORE INSERT ON Delivery
FOR EACH ROW
BEGIN
    IF NEW.delivery_status <> 'WAITING'
        OR (
        SELECT 1
        FROM Orders
        WHERE order_id = NEW.order_id
        AND order_status = 'READY'
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Delivery must start as WAITING for a READY order.';
    END IF;
END$$

-- Trigger 30: Validate delivery state, courier eligibility and historical timestamps.
DROP TRIGGER IF EXISTS trg_validate_delivery_transition_and_courier$$
CREATE TRIGGER trg_validate_delivery_transition_and_courier
BEFORE UPDATE ON Delivery
FOR EACH ROW
BEGIN
    IF NOT (OLD.delivery_id <=> NEW.delivery_id AND OLD.order_id <=> NEW.order_id) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Delivery identity cannot be changed.';
    END IF;
    IF OLD.delivery_status <> NEW.delivery_status THEN
        IF NOT (CASE OLD.delivery_status
            WHEN 'WAITING' THEN NEW.delivery_status IN ('ASSIGNED')
            WHEN 'ASSIGNED' THEN NEW.delivery_status IN ('PICKED_UP', 'FAILED')
            WHEN 'PICKED_UP' THEN NEW.delivery_status IN ('DELIVERED', 'FAILED')
            ELSE FALSE
        END) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid delivery transition.';
        END IF;
        IF (SELECT 1 FROM Orders WHERE order_id = OLD.order_id AND order_status =
            CASE OLD.delivery_status WHEN 'PICKED_UP' THEN 'ON_THE_WAY' ELSE 'READY' END LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid order status for delivery transition.';
        END IF;
        IF NEW.delivery_status = 'ASSIGNED'
            AND (
            SELECT 1
            FROM Courier c
            JOIN Orders o ON o.order_id = OLD.order_id
            WHERE c.courier_id = NEW.courier_id AND c.is_active = TRUE AND c.is_available = TRUE
            AND (c.restaurant_id IS NULL OR c.restaurant_id = o.restaurant_id) LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Courier is not eligible for this order.';
        END IF;
    END IF;
    IF OLD.delivery_status <> 'WAITING'
        AND (NOT (OLD.courier_id <=> NEW.courier_id
        AND OLD.assigned_at <=> NEW.assigned_at)) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Assigned courier cannot be changed.';
    END IF;
    IF OLD.picked_up_at IS NOT NULL AND NOT (OLD.picked_up_at <=> NEW.picked_up_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Pickup time cannot be changed.';
    END IF;
    IF OLD.delivered_at IS NOT NULL AND NOT (OLD.delivered_at <=> NEW.delivered_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Delivery time cannot be changed.';
    END IF;
END$$

-- Trigger 31: Preserve delivery history.
DROP TRIGGER IF EXISTS trg_prevent_delivery_deletion$$
CREATE TRIGGER trg_prevent_delivery_deletion
BEFORE DELETE ON Delivery
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Delivery history cannot be deleted.';
END$$

-- ============================================================
-- 12. Campaign Management
-- ============================================================

-- Trigger 32: Require a CREATED order and an active campaign of the correct type and date.
DROP TRIGGER IF EXISTS trg_validate_order_campaign_eligibility$$
CREATE TRIGGER trg_validate_order_campaign_eligibility
BEFORE INSERT ON OrderCampaign
FOR EACH ROW
BEGIN
    IF (
        SELECT 1
        FROM Orders
        WHERE order_id = NEW.order_id
        AND order_status = 'CREATED'
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Campaign requires a CREATED order.';
    END IF;
    IF (
        SELECT 1
        FROM Campaign c
        JOIN Orders o ON o.order_id = NEW.order_id
        WHERE c.campaign_id = NEW.campaign_id
        AND c.is_active = TRUE
        AND NEW.applied_at >= c.start_date
        AND NEW.applied_at < c.end_date
        AND (c.campaign_type = 'ALL'
        OR c.campaign_type = CASE
            WHEN o.warehouse_id IS NOT NULL THEN 'MARKET'
            ELSE 'YEMEK'
        END)
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Campaign is not applicable.';
    END IF;
END$$

-- Trigger 33: Protect the applied historical campaign and discount.
DROP TRIGGER IF EXISTS trg_prevent_order_campaign_updates$$
CREATE TRIGGER trg_prevent_order_campaign_updates
BEFORE UPDATE ON OrderCampaign
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Historical campaign usage cannot be changed.';
END$$

-- Trigger 34: Preserve historical campaign usage.
DROP TRIGGER IF EXISTS trg_prevent_order_campaign_deletion$$
CREATE TRIGGER trg_prevent_order_campaign_deletion
BEFORE DELETE ON OrderCampaign
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Historical campaign usage cannot be deleted.';
END$$

DELIMITER ;
