-- 05 | Roles and identity-scoped database API (MySQL 8).
-- Run as trusted schema owner. No user accounts or passwords are created here.
-- Individual DB accounts: getir_c_<customer_id> and getir_k_<courier_id>.
-- Do not use anonymous/proxy accounts or grant direct base table access to these users.
USE order_management;
CREATE ROLE IF NOT EXISTS 'getir_customer', 'getir_admin', 'getir_courier';

DELIMITER $$
DROP PROCEDURE IF EXISTS sp_resolve_actor$$
CREATE PROCEDURE sp_resolve_actor(IN p_kind CHAR(1), OUT p_actor BIGINT UNSIGNED)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_login VARCHAR(32);
    SET v_login = SUBSTRING_INDEX(USER(), '@', 1);
    IF p_kind NOT IN ('c', 'k') OR p_kind IS NULL
       OR NOT REGEXP_LIKE(v_login, CONCAT('^getir_', p_kind, '_[1-9][0-9]{0,17}$'), 'c') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid account identity.';
    END IF;
    SET p_actor = CAST(SUBSTRING(v_login, 9) AS UNSIGNED);
    IF (p_kind = 'c' AND NOT EXISTS (
            SELECT 1 FROM Customer WHERE customer_id = p_actor AND is_active = TRUE))
       OR (p_kind = 'k' AND NOT EXISTS (
            SELECT 1 FROM Courier WHERE courier_id = p_actor AND is_active = TRUE)) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account is inactive or missing.';
    END IF;
END$$

DROP PROCEDURE IF EXISTS sp_customer_save_address$$
CREATE PROCEDURE sp_customer_save_address(
    INOUT p_address_id BIGINT UNSIGNED,
    IN p_title VARCHAR(100),
    IN p_city VARCHAR(100),
    IN p_district VARCHAR(100),
    IN p_detail TEXT,
    IN p_lat DECIMAL(10, 7),
    IN p_lon DECIMAL(10, 7)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_save_address(v_actor, p_address_id, p_title, p_city, p_district, p_detail, p_lat, p_lon);
END$$

DROP PROCEDURE IF EXISTS sp_customer_set_default_address$$
CREATE PROCEDURE sp_customer_set_default_address(
    IN p_address_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_set_default_address(v_actor, p_address_id);
END$$

DROP PROCEDURE IF EXISTS sp_customer_deactivate_address$$
CREATE PROCEDURE sp_customer_deactivate_address(
    IN p_address_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_deactivate_address(v_actor, p_address_id);
END$$

DROP PROCEDURE IF EXISTS sp_customer_set_cart_source$$
CREATE PROCEDURE sp_customer_set_cart_source(
    IN p_type VARCHAR(10),
    IN p_source_id BIGINT UNSIGNED,
    OUT p_cart_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_set_cart_source(v_actor, p_type, p_source_id, p_cart_id);
END$$

DROP PROCEDURE IF EXISTS sp_customer_add_cart_item$$
CREATE PROCEDURE sp_customer_add_cart_item(
    IN p_cart_id BIGINT UNSIGNED,
    IN p_product_id BIGINT UNSIGNED,
    IN p_food_id BIGINT UNSIGNED,
    IN p_quantity INT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_add_cart_item(v_actor, p_cart_id, p_product_id, p_food_id, p_quantity);
END$$

DROP PROCEDURE IF EXISTS sp_customer_set_cart_item_quantity$$
CREATE PROCEDURE sp_customer_set_cart_item_quantity(
    IN p_cart_id BIGINT UNSIGNED,
    IN p_cart_item_id BIGINT UNSIGNED,
    IN p_quantity INT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_set_cart_item_quantity(v_actor, p_cart_id, p_cart_item_id, p_quantity);
END$$

DROP PROCEDURE IF EXISTS sp_customer_remove_cart_item$$
CREATE PROCEDURE sp_customer_remove_cart_item(
    IN p_cart_id BIGINT UNSIGNED,
    IN p_cart_item_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_remove_cart_item(v_actor, p_cart_id, p_cart_item_id);
END$$

DROP PROCEDURE IF EXISTS sp_customer_create_order$$
CREATE PROCEDURE sp_customer_create_order(
    IN p_cart_id BIGINT UNSIGNED,
    IN p_address_id BIGINT UNSIGNED,
    IN p_delivery_fee DECIMAL(10, 2),
    IN p_campaign_code VARCHAR(50),
    OUT p_order_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_create_order(v_actor, p_cart_id, p_address_id, p_delivery_fee, p_campaign_code, p_order_id);
END$$

DROP PROCEDURE IF EXISTS sp_customer_cancel_order$$
CREATE PROCEDURE sp_customer_cancel_order(
    IN p_order_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_cancel_order(v_actor, p_order_id);
END$$

DROP PROCEDURE IF EXISTS sp_customer_process_payment$$
CREATE PROCEDURE sp_customer_process_payment(
    IN p_order_id BIGINT UNSIGNED,
    IN p_success BOOLEAN,
    IN p_reference VARCHAR(100),
    OUT p_payment_id BIGINT UNSIGNED,
    OUT p_amount DECIMAL(30, 2)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_process_payment(v_actor, p_order_id, p_success, p_reference, p_payment_id, p_amount);
END$$

DROP PROCEDURE IF EXISTS sp_customer_submit_review$$
CREATE PROCEDURE sp_customer_submit_review(
    IN p_order_id BIGINT UNSIGNED,
    IN p_rating TINYINT UNSIGNED,
    IN p_comment TEXT,
    OUT p_review_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_submit_review(v_actor, p_order_id, p_rating, p_comment, p_review_id);
END$$

DROP PROCEDURE IF EXISTS sp_customer_update_review$$
CREATE PROCEDURE sp_customer_update_review(
    IN p_order_id BIGINT UNSIGNED,
    IN p_rating TINYINT UNSIGNED,
    IN p_comment TEXT
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    CALL sp_update_review(v_actor, p_order_id, p_rating, p_comment);
END$$

DROP PROCEDURE IF EXISTS sp_courier_update_delivery_status$$
CREATE PROCEDURE sp_courier_update_delivery_status(
    IN p_order_id BIGINT UNSIGNED,
    IN p_new_status VARCHAR(20)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('k', v_actor);
    CALL sp_update_delivery_status(p_order_id, v_actor, p_new_status);
END$$

DROP PROCEDURE IF EXISTS sp_customer_profile$$
CREATE PROCEDURE sp_customer_profile()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT customer_id, first_name, last_name, email, phone, created_at
    FROM Customer WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_update_profile$$
CREATE PROCEDURE sp_customer_update_profile(
    IN p_first_name VARCHAR(100), IN p_last_name VARCHAR(100),
    IN p_email VARCHAR(255), IN p_phone VARCHAR(20), IN p_password_hash VARCHAR(255)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    UPDATE Customer SET first_name = p_first_name, last_name = p_last_name,
        email = p_email, phone = p_phone,
        password_hash = COALESCE(p_password_hash, password_hash)
    WHERE customer_id = v_actor AND is_active = TRUE;
END$$

DROP PROCEDURE IF EXISTS sp_customer_list_addresses$$
CREATE PROCEDURE sp_customer_list_addresses()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT * FROM vw_customer_addresses WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_list_cart_items$$
CREATE PROCEDURE sp_customer_list_cart_items()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT * FROM vw_cart_item_details WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_list_cart_totals$$
CREATE PROCEDURE sp_customer_list_cart_totals()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT * FROM vw_cart_totals WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_list_orders$$
CREATE PROCEDURE sp_customer_list_orders()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT * FROM vw_order_summary WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_list_order_items$$
CREATE PROCEDURE sp_customer_list_order_items()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT * FROM vw_order_item_details WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_list_payments$$
CREATE PROCEDURE sp_customer_list_payments()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT * FROM vw_payment_attempts WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_list_reviews$$
CREATE PROCEDURE sp_customer_list_reviews()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT * FROM vw_review_details WHERE customer_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_customer_order_history$$
CREATE PROCEDURE sp_customer_order_history(IN p_order_id BIGINT UNSIGNED)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('c', v_actor);
    SELECT h.history_id, h.order_id, h.old_status, h.new_status, h.changed_at, h.note
    FROM OrderStatusHistory h JOIN Orders o ON o.order_id = h.order_id
    JOIN Address a ON a.address_id = o.address_id
    WHERE a.customer_id = v_actor AND h.order_id = p_order_id
    ORDER BY h.history_id;
END$$

DROP PROCEDURE IF EXISTS sp_courier_list_deliveries$$
CREATE PROCEDURE sp_courier_list_deliveries()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('k', v_actor);
    SELECT * FROM vw_delivery_details WHERE courier_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_courier_set_availability$$
CREATE PROCEDURE sp_courier_set_availability(IN p_available BOOLEAN)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('k', v_actor);
    IF p_available IS NULL OR p_available NOT IN (0, 1) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid availability.';
    END IF;
    UPDATE Courier SET is_available = p_available
    WHERE courier_id = v_actor AND is_active = TRUE;
END$$

DROP PROCEDURE IF EXISTS sp_courier_get_availability$$
CREATE PROCEDURE sp_courier_get_availability()
SQL SECURITY DEFINER
BEGIN
    DECLARE v_actor BIGINT UNSIGNED;
    CALL sp_resolve_actor('k', v_actor);
    SELECT * FROM vw_courier_availability WHERE courier_id = v_actor;
END$$

DROP PROCEDURE IF EXISTS sp_admin_customer_list$$
CREATE PROCEDURE sp_admin_customer_list()
SQL SECURITY DEFINER
BEGIN
    SELECT customer_id, first_name, last_name, email, phone, created_at, is_active
    FROM Customer;
END$$

DROP PROCEDURE IF EXISTS sp_admin_customer_auth$$
CREATE PROCEDURE sp_admin_customer_auth(IN p_email VARCHAR(255))
SQL SECURITY DEFINER
BEGIN
    SELECT customer_id, password_hash, is_active FROM Customer WHERE email = p_email;
END$$

DROP PROCEDURE IF EXISTS sp_admin_set_customer_active$$
CREATE PROCEDURE sp_admin_set_customer_active(IN p_customer_id BIGINT UNSIGNED, IN p_active BOOLEAN)
SQL SECURITY DEFINER
BEGIN
    IF p_active IS NULL OR p_active NOT IN (0, 1) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid account status.';
    END IF;
    UPDATE Customer SET is_active = p_active WHERE customer_id = p_customer_id;
END$$

DELIMITER ;

-- Grants are explicit: no direct customer/courier DML or unfiltered personal views.
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_save_address TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_set_default_address TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_deactivate_address TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_set_cart_source TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_add_cart_item TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_set_cart_item_quantity TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_remove_cart_item TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_create_order TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_cancel_order TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_process_payment TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_submit_review TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_update_review TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_profile TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_update_profile TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_list_addresses TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_list_cart_items TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_list_cart_totals TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_list_orders TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_list_order_items TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_list_payments TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_list_reviews TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_customer_order_history TO 'getir_customer';
GRANT EXECUTE ON PROCEDURE order_management.sp_courier_update_delivery_status TO 'getir_courier';
GRANT EXECUTE ON PROCEDURE order_management.sp_courier_list_deliveries TO 'getir_courier';
GRANT EXECUTE ON PROCEDURE order_management.sp_courier_set_availability TO 'getir_courier';
GRANT EXECUTE ON PROCEDURE order_management.sp_courier_get_availability TO 'getir_courier';
GRANT EXECUTE ON PROCEDURE order_management.sp_admin_customer_list TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_admin_customer_auth TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_admin_set_customer_active TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_customer TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_address TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_set_default_address TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_deactivate_address TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_market_category TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_food_category TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_warehouse TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_market_product TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_set_inventory_quantity TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_restaurant TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_food_item TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_advance_order_preparation TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_courier TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_assign_courier TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_save_campaign TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_cancel_order TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_expire_order TO 'getir_admin';
GRANT EXECUTE ON PROCEDURE order_management.sp_expire_orders TO 'getir_admin';
GRANT SELECT ON order_management.vw_customer_addresses TO 'getir_admin';
GRANT SELECT ON order_management.vw_market_inventory TO 'getir_admin';
GRANT SELECT ON order_management.vw_available_market_products TO 'getir_admin';
GRANT SELECT ON order_management.vw_restaurant_menu TO 'getir_admin';
GRANT SELECT ON order_management.vw_available_food_items TO 'getir_admin';
GRANT SELECT ON order_management.vw_cart_item_details TO 'getir_admin';
GRANT SELECT ON order_management.vw_cart_totals TO 'getir_admin';
GRANT SELECT ON order_management.vw_order_item_details TO 'getir_admin';
GRANT SELECT ON order_management.vw_order_totals TO 'getir_admin';
GRANT SELECT ON order_management.vw_order_summary TO 'getir_admin';
GRANT SELECT ON order_management.vw_payment_attempts TO 'getir_admin';
GRANT SELECT ON order_management.vw_courier_availability TO 'getir_admin';
GRANT SELECT ON order_management.vw_delivery_details TO 'getir_admin';
GRANT SELECT ON order_management.vw_campaign_usage TO 'getir_admin';
GRANT SELECT ON order_management.vw_review_details TO 'getir_admin';
GRANT SELECT ON order_management.vw_daily_order_statistics TO 'getir_admin';
GRANT SELECT ON order_management.vw_product_sales TO 'getir_admin';
GRANT SELECT ON order_management.vw_restaurant_performance TO 'getir_admin';
GRANT SELECT ON order_management.vw_courier_performance TO 'getir_admin';
GRANT SELECT ON order_management.vw_admin_dashboard TO 'getir_admin';
GRANT SELECT ON order_management.Warehouse TO 'getir_admin';
GRANT SELECT ON order_management.Restaurant TO 'getir_admin';
GRANT SELECT ON order_management.FoodCategory TO 'getir_admin';
GRANT SELECT ON order_management.MarketCategory TO 'getir_admin';
GRANT SELECT ON order_management.MarketProduct TO 'getir_admin';
GRANT SELECT ON order_management.FoodItem TO 'getir_admin';
GRANT SELECT ON order_management.Inventory TO 'getir_admin';
GRANT SELECT ON order_management.Campaign TO 'getir_admin';
GRANT SELECT ON order_management.OrderStatusHistory TO 'getir_admin';
GRANT SELECT ON order_management.OrderCampaign TO 'getir_admin';
GRANT SELECT ON order_management.vw_available_market_products TO 'getir_customer';
GRANT SELECT ON order_management.vw_available_food_items TO 'getir_customer';
GRANT SELECT ON order_management.vw_campaign_usage TO 'getir_customer';

-- Provision accounts separately, as DBA, only after real customer/courier IDs exist.
-- Example (replace placeholder with a unique strong secret; never commit it):
-- CREATE USER 'getir_c_1'@'localhost' IDENTIFIED BY '<unique secret>';
-- GRANT 'getir_customer' TO 'getir_c_1'@'localhost';
-- SET DEFAULT ROLE 'getir_customer' TO 'getir_c_1'@'localhost';
-- For courier: getir_k_1 + getir_courier. Admin: dedicated trusted service account.
-- Do not grant other roles, base tables, core procedures or CREATE USER to end users.
SHOW GRANTS FOR 'getir_customer';
SHOW GRANTS FOR 'getir_courier';
SHOW GRANTS FOR 'getir_admin';
