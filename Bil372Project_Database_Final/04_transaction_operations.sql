/*
 * BIL372 | Market and Food Order Management
 * Transactional application API
 * Public signatures retained; explicit guards, assignments and transaction ownership.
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
-- 01. Customer and Address Management
-- ============================================================

-- Procedure 01: Insert or update a customer account.
DROP PROCEDURE IF EXISTS sp_save_customer$$
CREATE PROCEDURE sp_save_customer(
    INOUT p_id BIGINT UNSIGNED,
    IN p_first_name VARCHAR(100),
    IN p_last_name VARCHAR(100),
    IN p_email VARCHAR(255),
    IN p_phone VARCHAR(20),
    IN p_password_hash VARCHAR(255),
    IN p_is_active BOOLEAN
)
SQL SECURITY DEFINER
save_record: BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_id IS NULL THEN
        INSERT INTO Customer SET
            first_name = p_first_name,
            last_name = p_last_name,
            email = p_email,
            phone = p_phone,
            password_hash = p_password_hash,
            is_active = p_is_active;
        SET p_id = LAST_INSERT_ID();
        COMMIT;
        LEAVE save_record;
    END IF;
    SELECT customer_id
    INTO v_id
    FROM Customer
    WHERE customer_id = p_id
    FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Record not found.';
    END IF;

    UPDATE Customer
        SET first_name = p_first_name,
            last_name = p_last_name,
            email = p_email,
            phone = p_phone,
            password_hash = p_password_hash,
            is_active = p_is_active
    WHERE customer_id = p_id;
    COMMIT;
END$$

-- Procedure 02: Insert or update an active address owned by the customer.
DROP PROCEDURE IF EXISTS sp_save_address$$
CREATE PROCEDURE sp_save_address(
    IN p_customer_id BIGINT UNSIGNED,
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
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    IF p_address_id IS NULL THEN
        INSERT INTO Address SET
            customer_id = p_customer_id,
            title = p_title,
            city = p_city,
            district = p_district,
            address_detail = p_detail,
            latitude = p_lat,
            longitude = p_lon;
        SET p_address_id = LAST_INSERT_ID();
    ELSE
        IF (
            SELECT 1
            FROM Address
            WHERE address_id = p_address_id
            AND customer_id = p_customer_id
            AND is_active = TRUE
            LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Active address not found for customer.';
        END IF;
        UPDATE Address
            SET title = p_title,
                city = p_city,
                district = p_district,
                address_detail = p_detail,
                latitude = p_lat,
                longitude = p_lon
        WHERE address_id = p_address_id;
    END IF;
    COMMIT;
END$$

-- Procedure 03: Atomically switch the customer default address.
DROP PROCEDURE IF EXISTS sp_set_default_address$$
CREATE PROCEDURE sp_set_default_address(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_address_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    IF (
        SELECT 1
        FROM Address
        WHERE address_id = p_address_id
        AND customer_id = p_customer_id
        AND is_active = TRUE
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active address not found for customer.';
    END IF;
    UPDATE Address
        SET is_default = FALSE
    WHERE customer_id = p_customer_id AND is_default = TRUE AND address_id <> p_address_id;
    UPDATE Address
        SET is_default = TRUE
    WHERE address_id = p_address_id;
    COMMIT;
END$$

-- Procedure 04: Soft-delete an address and clear its default flag.
DROP PROCEDURE IF EXISTS sp_deactivate_address$$
CREATE PROCEDURE sp_deactivate_address(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_address_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    IF (
        SELECT 1
        FROM Address
        WHERE address_id = p_address_id
        AND customer_id = p_customer_id
        AND is_active = TRUE
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active address not found for customer.';
    END IF;
    UPDATE Address
        SET is_default = FALSE,
            is_active = FALSE
    WHERE address_id = p_address_id;
    COMMIT;
END$$

-- ============================================================
-- 02. Category Management
-- ============================================================

-- Procedure 05: Insert or update a market category with a hierarchy lock.
DROP PROCEDURE IF EXISTS sp_save_market_category$$
CREATE PROCEDURE sp_save_market_category(
    INOUT p_category_id BIGINT UNSIGNED,
    IN p_name VARCHAR(150),
    IN p_description TEXT,
    IN p_parent_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_lock INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        IF v_lock = 1 THEN
            DO RELEASE_LOCK('order_management:market_category');
        END IF;
        RESIGNAL;
    END;
    SET v_lock = GET_LOCK('order_management:market_category', 10);
    IF COALESCE(v_lock, 0) <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Could not acquire category lock.';
    END IF;
    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_category_id IS NULL THEN
        INSERT INTO MarketCategory SET
            name = p_name,
            description = p_description,
            parent_category_id = p_parent_id;
        SET p_category_id = LAST_INSERT_ID();
    ELSE
        IF (SELECT 1 FROM MarketCategory WHERE market_category_id = p_category_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Category not found.';
        END IF;
        UPDATE MarketCategory
            SET name = p_name,
                description = p_description,
                parent_category_id = p_parent_id
        WHERE market_category_id = p_category_id;
    END IF;
    COMMIT;
    DO RELEASE_LOCK('order_management:market_category');
END$$

-- Procedure 06: Insert or update a food category with a hierarchy lock.
DROP PROCEDURE IF EXISTS sp_save_food_category$$
CREATE PROCEDURE sp_save_food_category(
    INOUT p_category_id BIGINT UNSIGNED,
    IN p_name VARCHAR(150),
    IN p_description TEXT,
    IN p_parent_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_lock INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        IF v_lock = 1 THEN
            DO RELEASE_LOCK('order_management:food_category');
        END IF;
        RESIGNAL;
    END;
    SET v_lock = GET_LOCK('order_management:food_category', 10);
    IF COALESCE(v_lock, 0) <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Could not acquire category lock.';
    END IF;
    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_category_id IS NULL THEN
        INSERT INTO FoodCategory SET
            name = p_name,
            description = p_description,
            parent_category_id = p_parent_id;
        SET p_category_id = LAST_INSERT_ID();
    ELSE
        IF (SELECT 1 FROM FoodCategory WHERE food_category_id = p_category_id LIMIT 1) IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Category not found.';
        END IF;
        UPDATE FoodCategory
            SET name = p_name,
                description = p_description,
                parent_category_id = p_parent_id
        WHERE food_category_id = p_category_id;
    END IF;
    COMMIT;
    DO RELEASE_LOCK('order_management:food_category');
END$$

-- ============================================================
-- 03. Catalog and Inventory Management
-- ============================================================

-- Procedure 07: Insert or update a warehouse.
DROP PROCEDURE IF EXISTS sp_save_warehouse$$
CREATE PROCEDURE sp_save_warehouse(
    INOUT p_id BIGINT UNSIGNED,
    IN p_name VARCHAR(150),
    IN p_city VARCHAR(100),
    IN p_district VARCHAR(100),
    IN p_address_detail TEXT,
    IN p_latitude DECIMAL(10, 7),
    IN p_longitude DECIMAL(10, 7),
    IN p_is_active BOOLEAN
)
SQL SECURITY DEFINER
save_record: BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_id IS NULL THEN
        INSERT INTO Warehouse SET
            name = p_name,
            city = p_city,
            district = p_district,
            address_detail = p_address_detail,
            latitude = p_latitude,
            longitude = p_longitude,
            is_active = p_is_active;
        SET p_id = LAST_INSERT_ID();
        COMMIT;
        LEAVE save_record;
    END IF;
    SELECT warehouse_id
    INTO v_id
    FROM Warehouse
    WHERE warehouse_id = p_id
    FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Record not found.';
    END IF;

    UPDATE Warehouse
        SET name = p_name,
            city = p_city,
            district = p_district,
            address_detail = p_address_detail,
            latitude = p_latitude,
            longitude = p_longitude,
            is_active = p_is_active
    WHERE warehouse_id = p_id;
    COMMIT;
END$$

-- Procedure 08: Insert or update a market product.
DROP PROCEDURE IF EXISTS sp_save_market_product$$
CREATE PROCEDURE sp_save_market_product(
    INOUT p_id BIGINT UNSIGNED,
    IN p_market_category_id BIGINT UNSIGNED,
    IN p_product_name VARCHAR(200),
    IN p_description TEXT,
    IN p_barcode VARCHAR(50),
    IN p_unit VARCHAR(30),
    IN p_unit_price DECIMAL(10, 2),
    IN p_is_active BOOLEAN
)
SQL SECURITY DEFINER
save_record: BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_id IS NULL THEN
        INSERT INTO MarketProduct SET
            market_category_id = p_market_category_id,
            product_name = p_product_name,
            description = p_description,
            barcode = p_barcode,
            unit = p_unit,
            unit_price = p_unit_price,
            is_active = p_is_active;
        SET p_id = LAST_INSERT_ID();
        COMMIT;
        LEAVE save_record;
    END IF;
    SELECT market_product_id
    INTO v_id
    FROM MarketProduct
    WHERE market_product_id = p_id
    FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Record not found.';
    END IF;

    UPDATE MarketProduct
        SET market_category_id = p_market_category_id,
            product_name = p_product_name,
            description = p_description,
            barcode = p_barcode,
            unit = p_unit,
            unit_price = p_unit_price,
            is_active = p_is_active
    WHERE market_product_id = p_id;
    COMMIT;
END$$

-- Procedure 09: Set physical stock without violating existing reservations.
DROP PROCEDURE IF EXISTS sp_set_inventory_quantity$$
CREATE PROCEDURE sp_set_inventory_quantity(
    IN p_warehouse_id BIGINT UNSIGNED,
    IN p_product_id BIGINT UNSIGNED,
    IN p_quantity INT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_quantity IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Quantity is required.';
    END IF;
    INSERT INTO Inventory SET
            warehouse_id = p_warehouse_id,
            market_product_id = p_product_id,
            quantity = p_quantity,
            reserved_quantity = 0
    ON DUPLICATE KEY UPDATE quantity = p_quantity;
    COMMIT;
END$$

-- Procedure 10: Insert or update restaurant details and availability.
DROP PROCEDURE IF EXISTS sp_save_restaurant$$
CREATE PROCEDURE sp_save_restaurant(
    INOUT p_id BIGINT UNSIGNED,
    IN p_name VARCHAR(200),
    IN p_phone VARCHAR(20),
    IN p_email VARCHAR(255),
    IN p_city VARCHAR(100),
    IN p_district VARCHAR(100),
    IN p_address_detail TEXT,
    IN p_latitude DECIMAL(10, 7),
    IN p_longitude DECIMAL(10, 7),
    IN p_minimum_order_amount DECIMAL(10, 2),
    IN p_estimated_prep_time INT UNSIGNED,
    IN p_is_active BOOLEAN,
    IN p_is_open BOOLEAN
)
SQL SECURITY DEFINER
save_record: BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_id IS NULL THEN
        INSERT INTO Restaurant SET
            name = p_name,
            phone = p_phone,
            email = p_email,
            city = p_city,
            district = p_district,
            address_detail = p_address_detail,
            latitude = p_latitude,
            longitude = p_longitude,
            minimum_order_amount = p_minimum_order_amount,
            estimated_prep_time = p_estimated_prep_time,
            is_active = p_is_active,
            is_open = p_is_open;
        SET p_id = LAST_INSERT_ID();
        COMMIT;
        LEAVE save_record;
    END IF;
    SELECT restaurant_id
    INTO v_id
    FROM Restaurant
    WHERE restaurant_id = p_id
    FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Record not found.';
    END IF;

    UPDATE Restaurant
        SET name = p_name,
            phone = p_phone,
            email = p_email,
            city = p_city,
            district = p_district,
            address_detail = p_address_detail,
            latitude = p_latitude,
            longitude = p_longitude,
            minimum_order_amount = p_minimum_order_amount,
            estimated_prep_time = p_estimated_prep_time,
            is_active = p_is_active,
            is_open = p_is_open
    WHERE restaurant_id = p_id;
    COMMIT;
END$$

-- Procedure 11: Insert or update a food item.
DROP PROCEDURE IF EXISTS sp_save_food_item$$
CREATE PROCEDURE sp_save_food_item(
    INOUT p_id BIGINT UNSIGNED,
    IN p_restaurant_id BIGINT UNSIGNED,
    IN p_food_category_id BIGINT UNSIGNED,
    IN p_food_name VARCHAR(200),
    IN p_description TEXT,
    IN p_price DECIMAL(10, 2),
    IN p_is_available BOOLEAN,
    IN p_preparation_time INT UNSIGNED
)
SQL SECURITY DEFINER
save_record: BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_id IS NULL THEN
        INSERT INTO FoodItem SET
            restaurant_id = p_restaurant_id,
            food_category_id = p_food_category_id,
            food_name = p_food_name,
            description = p_description,
            price = p_price,
            is_available = p_is_available,
            preparation_time = p_preparation_time;
        SET p_id = LAST_INSERT_ID();
        COMMIT;
        LEAVE save_record;
    END IF;
    SELECT food_item_id
    INTO v_id
    FROM FoodItem
    WHERE food_item_id = p_id
    FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Record not found.';
    END IF;

    UPDATE FoodItem
        SET restaurant_id = p_restaurant_id,
            food_category_id = p_food_category_id,
            food_name = p_food_name,
            description = p_description,
            price = p_price,
            is_available = p_is_available,
            preparation_time = p_preparation_time
    WHERE food_item_id = p_id;
    COMMIT;
END$$

-- ============================================================
-- 04. Cart Management
-- ============================================================

-- Procedure 12: Create or select a cart and set its warehouse or restaurant.
DROP PROCEDURE IF EXISTS sp_set_cart_source$$
CREATE PROCEDURE sp_set_cart_source(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_type VARCHAR(10),
    IN p_source_id BIGINT UNSIGNED,
    OUT p_cart_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_source BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    IF p_type IS NULL OR p_type NOT IN ('MARKET', 'YEMEK') OR p_source_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid cart type or source.';
    END IF;
    SELECT cart_id
    INTO p_cart_id
    FROM Cart
    WHERE customer_id = p_customer_id AND cart_type = p_type
    FOR UPDATE;
    IF p_type = 'MARKET' THEN
        SELECT warehouse_id
        INTO v_source
        FROM Warehouse
        WHERE warehouse_id = p_source_id AND is_active = TRUE
        FOR UPDATE;
    ELSE
        SELECT restaurant_id
        INTO v_source
        FROM Restaurant
        WHERE restaurant_id = p_source_id AND is_active = TRUE AND is_open = TRUE
        FOR UPDATE;
    END IF;
    IF v_source IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart source is unavailable.';
    END IF;
    INSERT INTO Cart SET
            customer_id = p_customer_id,
            warehouse_id = IF(p_type = 'MARKET', p_source_id, NULL),
            restaurant_id = IF(p_type = 'YEMEK', p_source_id, NULL)
    ON DUPLICATE KEY UPDATE warehouse_id = IF(p_type = 'MARKET', p_source_id, NULL), restaurant_id = IF(p_type = 'YEMEK', p_source_id, NULL);
    SELECT cart_id
    INTO p_cart_id
    FROM Cart
    WHERE customer_id = p_customer_id AND cart_type = p_type;
    COMMIT;
END$$

-- Procedure 13: Add an item or increase its quantity after availability checks.
DROP PROCEDURE IF EXISTS sp_add_cart_item$$
CREATE PROCEDURE sp_add_cart_item(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_cart_id BIGINT UNSIGNED,
    IN p_product_id BIGINT UNSIGNED,
    IN p_food_id BIGINT UNSIGNED,
    IN p_quantity INT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_cart BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_type VARCHAR(10);
    DECLARE v_wh BIGINT UNSIGNED;
    DECLARE v_rest BIGINT UNSIGNED;
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_product BIGINT UNSIGNED;
    DECLARE v_food BIGINT UNSIGNED;
    DECLARE v_qty BIGINT UNSIGNED;
    DECLARE v_ok BIGINT UNSIGNED;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    SELECT cart_id, cart_type, warehouse_id, restaurant_id
    INTO v_cart, v_type, v_wh, v_rest
    FROM Cart WHERE cart_id = p_cart_id AND customer_id = p_customer_id
    FOR UPDATE;
    IF v_cart IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart not found for customer.';
    END IF;
    IF p_quantity IS NULL OR p_quantity = 0 OR (p_product_id IS NULL) = (p_food_id IS NULL) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid item or quantity.';
    END IF;
    SET v_product = p_product_id, v_food = p_food_id;
    SELECT COALESCE(SUM(quantity), 0)+p_quantity
    INTO v_qty
    FROM CartItem
    WHERE cart_id = v_cart AND ((v_product IS NOT NULL AND market_product_id = v_product) OR (v_food IS NOT NULL AND food_item_id = v_food));
    IF v_qty > 4294967295 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Quantity exceeds column range.';
    END IF;
    SET v_ok = NULL;
    IF v_type = 'MARKET' THEN
        IF v_product IS NULL OR v_food IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid market item.';
        END IF;
        SELECT warehouse_id
        INTO v_ok
        FROM Warehouse
        WHERE warehouse_id = v_wh AND is_active = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Warehouse unavailable.';
        END IF;
        SET v_ok = NULL;
        SELECT market_product_id
        INTO v_ok
        FROM MarketProduct
        WHERE market_product_id = v_product AND is_active = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Market product unavailable.';
        END IF;
        SET v_ok = NULL;
        SELECT inventory_id
        INTO v_ok
        FROM Inventory
        WHERE warehouse_id = v_wh AND market_product_id = v_product
        AND quantity-reserved_quantity >= v_qty FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Insufficient available stock.';
        END IF;
    ELSE
        IF v_food IS NULL OR v_product IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid food item.';
        END IF;
        SELECT restaurant_id
        INTO v_ok
        FROM Restaurant
        WHERE restaurant_id = v_rest AND is_active = TRUE AND is_open = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Restaurant unavailable.';
        END IF;
        SET v_ok = NULL;
        SELECT food_item_id
        INTO v_ok
        FROM FoodItem
        WHERE food_item_id = v_food AND restaurant_id = v_rest AND is_available = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Food item unavailable.';
        END IF;
    END IF;
    INSERT INTO CartItem SET
            cart_id = v_cart,
            market_product_id = v_product,
            food_item_id = v_food,
            quantity = v_qty
    ON DUPLICATE KEY UPDATE quantity = v_qty;
    UPDATE Cart
        SET updated_at = SYSDATE()
    WHERE cart_id = v_cart;
    COMMIT;
END$$

-- Procedure 14: Change the quantity of an existing cart item.
DROP PROCEDURE IF EXISTS sp_set_cart_item_quantity$$
CREATE PROCEDURE sp_set_cart_item_quantity(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_cart_id BIGINT UNSIGNED,
    IN p_cart_item_id BIGINT UNSIGNED,
    IN p_quantity INT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_cart BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_type VARCHAR(10);
    DECLARE v_wh BIGINT UNSIGNED;
    DECLARE v_rest BIGINT UNSIGNED;
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_product BIGINT UNSIGNED;
    DECLARE v_food BIGINT UNSIGNED;
    DECLARE v_qty BIGINT UNSIGNED;
    DECLARE v_ok BIGINT UNSIGNED;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    SELECT cart_id, cart_type, warehouse_id, restaurant_id
    INTO v_cart, v_type, v_wh, v_rest
    FROM Cart WHERE cart_id = p_cart_id AND customer_id = p_customer_id
    FOR UPDATE;
    IF v_cart IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart not found for customer.';
    END IF;
    IF p_quantity IS NULL OR p_quantity = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Quantity must be positive.';
    END IF;
    SELECT market_product_id,
        food_item_id
    INTO v_product,
        v_food
    FROM CartItem
    WHERE cart_item_id = p_cart_item_id AND cart_id = v_cart
    FOR UPDATE;
    IF v_product IS NULL AND v_food IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart item not found.';
    END IF;
    SET v_qty = p_quantity;
    SET v_ok = NULL;
    IF v_type = 'MARKET' THEN
        IF v_product IS NULL OR v_food IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid market item.';
        END IF;
        SELECT warehouse_id
        INTO v_ok
        FROM Warehouse
        WHERE warehouse_id = v_wh AND is_active = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Warehouse unavailable.';
        END IF;
        SET v_ok = NULL;
        SELECT market_product_id
        INTO v_ok
        FROM MarketProduct
        WHERE market_product_id = v_product AND is_active = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Market product unavailable.';
        END IF;
        SET v_ok = NULL;
        SELECT inventory_id
        INTO v_ok
        FROM Inventory
        WHERE warehouse_id = v_wh AND market_product_id = v_product
        AND quantity-reserved_quantity >= v_qty FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Insufficient available stock.';
        END IF;
    ELSE
        IF v_food IS NULL OR v_product IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid food item.';
        END IF;
        SELECT restaurant_id
        INTO v_ok
        FROM Restaurant
        WHERE restaurant_id = v_rest AND is_active = TRUE AND is_open = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Restaurant unavailable.';
        END IF;
        SET v_ok = NULL;
        SELECT food_item_id
        INTO v_ok
        FROM FoodItem
        WHERE food_item_id = v_food AND restaurant_id = v_rest AND is_available = TRUE
        FOR UPDATE;
        IF v_ok IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Food item unavailable.';
        END IF;
    END IF;
    UPDATE CartItem
        SET quantity = v_qty
    WHERE cart_item_id = p_cart_item_id;
    UPDATE Cart
        SET updated_at = SYSDATE()
    WHERE cart_id = v_cart;
    COMMIT;
END$$

-- Procedure 15: Remove an item from a cart owned by the customer.
DROP PROCEDURE IF EXISTS sp_remove_cart_item$$
CREATE PROCEDURE sp_remove_cart_item(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_cart_id BIGINT UNSIGNED,
    IN p_cart_item_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_cart BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    SELECT cart_id
    INTO v_cart
    FROM Cart WHERE cart_id = p_cart_id AND customer_id = p_customer_id
    FOR UPDATE;
    IF v_cart IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart not found for customer.';
    END IF;
    DELETE FROM CartItem
    WHERE cart_item_id = p_cart_item_id AND cart_id = v_cart;
    IF ROW_COUNT() <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart item not found.';
    END IF;
    UPDATE Cart
        SET updated_at = SYSDATE()
    WHERE cart_id = v_cart;
    COMMIT;
END$$

-- ============================================================
-- 05. Order Management
-- ============================================================

-- Procedure 16: Create an order, save snapshots, reserve stock, apply a campaign and clear the cart.
DROP PROCEDURE IF EXISTS sp_create_order$$
CREATE PROCEDURE sp_create_order(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_cart_id BIGINT UNSIGNED,
    IN p_address_id BIGINT UNSIGNED,
    IN p_delivery_fee DECIMAL(10, 2),
    IN p_campaign_code VARCHAR(50),
    OUT p_order_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_cart BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_type VARCHAR(10);
    DECLARE v_wh BIGINT UNSIGNED;
    DECLARE v_rest BIGINT UNSIGNED;
    DECLARE v_customer BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_source BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_snapshot TEXT;
    DECLARE v_min_rest DECIMAL(10, 2) DEFAULT 0;
    DECLARE v_last BIGINT UNSIGNED DEFAULT 0;
    DECLARE v_next BIGINT UNSIGNED;
    DECLARE v_product BIGINT UNSIGNED;
    DECLARE v_food BIGINT UNSIGNED;
    DECLARE v_qty INT UNSIGNED;
    DECLARE v_name VARCHAR(200);
    DECLARE v_price DECIMAL(10, 2);
    DECLARE v_subtotal DECIMAL(30, 2) DEFAULT 0;
    DECLARE v_campaign BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_type VARCHAR(10);
    DECLARE v_discount_type VARCHAR(10);
    DECLARE v_discount_value DECIMAL(10, 2);
    DECLARE v_min_campaign DECIMAL(10, 2);
    DECLARE v_max_discount DECIMAL(10, 2);
    DECLARE v_limit INT UNSIGNED;
    DECLARE v_start DATETIME;
    DECLARE v_end DATETIME;
    DECLARE v_active BOOLEAN;
    DECLARE v_now DATETIME;
    DECLARE v_used BIGINT UNSIGNED;
    DECLARE v_discount DECIMAL(30, 2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT customer_id
    INTO v_customer
    FROM Customer
    WHERE customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active customer not found.';
    END IF;
    SELECT cart_id, cart_type, warehouse_id, restaurant_id
    INTO v_cart, v_type, v_wh, v_rest
    FROM Cart WHERE cart_id = p_cart_id AND customer_id = p_customer_id
    FOR UPDATE;
    IF v_cart IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart not found for customer.';
    END IF;
    IF p_delivery_fee IS NULL OR p_delivery_fee < 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid delivery fee.';
    END IF;
    SELECT CONCAT_WS(', ', address_detail, district, city)
    INTO v_snapshot
    FROM Address
    WHERE address_id = p_address_id AND customer_id = p_customer_id AND is_active = TRUE
    FOR UPDATE;
    IF v_snapshot IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Active delivery address not found.';
    END IF;
    IF v_type = 'MARKET' THEN
        SELECT warehouse_id
        INTO v_source
        FROM Warehouse
        WHERE warehouse_id = v_wh AND is_active = TRUE
        FOR UPDATE;
    ELSE
        SELECT restaurant_id, minimum_order_amount
        INTO v_source, v_min_rest
        FROM Restaurant
        WHERE restaurant_id = v_rest AND is_active = TRUE AND is_open = TRUE
        FOR UPDATE;
    END IF;
    IF v_source IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order source unavailable.';
    END IF;
    IF (SELECT 1 FROM CartItem WHERE cart_id = v_cart LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cart is empty.';
    END IF;
    INSERT INTO Orders SET
            address_id = p_address_id,
            warehouse_id = v_wh,
            restaurant_id = v_rest,
            delivery_fee = p_delivery_fee,
            delivery_address_snapshot = v_snapshot,
            created_at = SYSDATE(),
            updated_at = SYSDATE();
    SET p_order_id = LAST_INSERT_ID();
    item_loop: LOOP
        SELECT MIN(cart_item_id)
        INTO v_next
        FROM CartItem
        WHERE cart_id = v_cart AND cart_item_id > v_last;
        IF v_next IS NULL THEN
            LEAVE item_loop;
        END IF;
        SELECT market_product_id,
            food_item_id,
            quantity
        INTO v_product,
            v_food,
            v_qty
        FROM CartItem
        WHERE cart_item_id = v_next;
        SET v_name = NULL, v_price = NULL;
        IF v_type = 'MARKET' THEN
            SELECT product_name, unit_price
            INTO v_name, v_price
            FROM MarketProduct
            WHERE market_product_id = v_product AND is_active = TRUE
            FOR UPDATE;
            IF v_name IS NULL THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Market product unavailable.';
            END IF;
            UPDATE Inventory
                SET reserved_quantity = reserved_quantity+v_qty
            WHERE warehouse_id = v_wh AND market_product_id = v_product AND quantity-reserved_quantity >= v_qty;
            IF ROW_COUNT() <> 1 THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Insufficient available stock.';
            END IF;
        ELSE
            SELECT food_name, price
            INTO v_name, v_price
            FROM FoodItem
            WHERE food_item_id = v_food AND restaurant_id = v_rest AND is_available = TRUE
            FOR UPDATE;
            IF v_name IS NULL THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Food item unavailable.';
            END IF;
        END IF;
        INSERT INTO OrderItem SET
            order_id = p_order_id,
            market_product_id = v_product,
            food_item_id = v_food,
            product_name_snapshot = v_name,
            quantity = v_qty,
            unit_price = v_price;
        SET v_subtotal = v_subtotal+v_price*v_qty, v_last = v_next;
    END LOOP;
    IF v_type = 'YEMEK' AND v_subtotal < v_min_rest THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Restaurant minimum order amount not met.';
    END IF;
    IF p_campaign_code IS NOT NULL AND TRIM(p_campaign_code) <> '' THEN
        SELECT campaign_id,
            campaign_type,
            discount_type,
            discount_value,
            minimum_order_amount,
            maximum_discount,
        usage_limit, start_date, end_date, is_active
        INTO v_campaign, v_campaign_type, v_discount_type, v_discount_value, v_min_campaign, v_max_discount,
        v_limit, v_start, v_end, v_active
        FROM Campaign WHERE campaign_code = p_campaign_code
        FOR UPDATE;
        IF v_campaign IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Campaign not found.';
        END IF;
        SET v_now = SYSDATE();
        IF v_active <> TRUE
            OR v_now < v_start
            OR v_now >= v_end
            OR (v_campaign_type <> 'ALL'
            AND v_campaign_type <> v_type)
            OR v_subtotal < v_min_campaign THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Campaign conditions not met.';
        END IF;
        SELECT COUNT(*)
        INTO v_used
        FROM OrderCampaign oc
        JOIN Orders o ON o.order_id = oc.order_id
        WHERE oc.campaign_id = v_campaign AND o.order_status <> 'CANCELLED';
        IF v_limit IS NOT NULL AND v_used >= v_limit THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Campaign usage limit reached.';
        END IF;
        SET v_discount = IF(v_discount_type = 'PERCENTAGE', ROUND(v_subtotal*v_discount_value/100, 2), v_discount_value);
        SET v_discount = LEAST(v_discount, v_subtotal, COALESCE(v_max_discount, v_discount));
        IF v_discount > 99999999.99 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Discount exceeds storage range.';
        END IF;
        INSERT INTO OrderCampaign SET
            order_id = p_order_id,
            campaign_id = v_campaign,
            applied_discount = v_discount,
            applied_at = v_now;
    END IF;
    DELETE FROM CartItem
    WHERE cart_id = v_cart;
    UPDATE Cart
        SET updated_at = SYSDATE()
    WHERE cart_id = v_cart;
    COMMIT;
END$$

-- Procedure 17: Internal cancellation helper; caller owns the transaction.
DROP PROCEDURE IF EXISTS sp_cancel_order_core$$
CREATE PROCEDURE sp_cancel_order_core(
    IN p_order_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status VARCHAR(20);
    DECLARE v_wh BIGINT UNSIGNED;
    DECLARE v_created DATETIME;
    DECLARE v_expected BIGINT;
    DECLARE v_campaign BIGINT UNSIGNED;

    SELECT order_id,
        order_status,
        warehouse_id,
        created_at
    INTO v_order,
        v_status,
        v_wh,
        v_created
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF v_status NOT IN ('CREATED', 'CONFIRMED') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order cannot be cancelled.';
    END IF;
    IF v_status = 'CREATED' THEN
        IF v_wh IS NOT NULL THEN
            SELECT COUNT(DISTINCT market_product_id)
            INTO v_expected
            FROM OrderItem
            WHERE order_id = p_order_id;
            UPDATE Inventory i JOIN (
            SELECT market_product_id,
                SUM(quantity) AS qty
            FROM OrderItem
            WHERE order_id = p_order_id GROUP BY market_product_id
            ) s ON s.market_product_id = i.market_product_id AND i.warehouse_id = v_wh
                SET i.reserved_quantity = i.reserved_quantity-s.qty
            WHERE i.reserved_quantity >= s.qty;
            IF ROW_COUNT() <> v_expected OR v_expected = 0 THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Stock settlement failed.';
            END IF;
        END IF;
    ELSE
        IF v_wh IS NOT NULL THEN
            SELECT COUNT(DISTINCT market_product_id)
            INTO v_expected
            FROM OrderItem
            WHERE order_id = p_order_id;
            UPDATE Inventory i JOIN (
            SELECT market_product_id,
                SUM(quantity) AS qty
            FROM OrderItem
            WHERE order_id = p_order_id GROUP BY market_product_id
            ) s ON s.market_product_id = i.market_product_id AND i.warehouse_id = v_wh
                SET i.quantity = i.quantity+s.qty
            WHERE i.quantity+s.qty <= 4294967295;
            IF ROW_COUNT() <> v_expected OR v_expected = 0 THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Stock settlement failed.';
            END IF;
        END IF;
        UPDATE Payment
            SET payment_status = 'REFUNDED'
        WHERE order_id = p_order_id AND payment_status = 'SUCCESS';
        IF ROW_COUNT() <> 1 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Successful payment missing for refund.';
        END IF;
    END IF;
    UPDATE Payment
        SET payment_status = 'FAILED'
    WHERE order_id = p_order_id AND payment_status = 'PENDING';
    SET v_campaign = (SELECT campaign_id FROM OrderCampaign WHERE order_id = p_order_id);
    IF v_campaign IS NOT NULL THEN
        SELECT campaign_id
        INTO v_campaign
        FROM Campaign
        WHERE campaign_id = v_campaign
        FOR UPDATE;
    END IF;
    UPDATE Orders
        SET order_status = 'CANCELLED'
    WHERE order_id = p_order_id;
END$$

-- Procedure 18: Cancel a customer-owned order and settle stock and payment.
DROP PROCEDURE IF EXISTS sp_cancel_order$$
CREATE PROCEDURE sp_cancel_order(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_order_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id
    INTO v_order
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF (
        SELECT 1
        FROM Orders o
        JOIN Address a ON a.address_id = o.address_id
        WHERE o.order_id = p_order_id
        AND a.customer_id = p_customer_id
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order does not belong to customer.';
    END IF;
    CALL sp_cancel_order_core(p_order_id);
    COMMIT;
END$$

-- Procedure 19: Advance preparation state and create a waiting delivery when ready.
DROP PROCEDURE IF EXISTS sp_advance_order_preparation$$
CREATE PROCEDURE sp_advance_order_preparation(
    IN p_order_id BIGINT UNSIGNED,
    IN p_new_status VARCHAR(20)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id, order_status
    INTO v_order, v_status
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF p_new_status IS NULL
        OR NOT (CASE v_status
            WHEN 'CONFIRMED' THEN p_new_status = 'PREPARING'
            WHEN 'PREPARING' THEN p_new_status = 'READY'
            ELSE FALSE
        END) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid preparation transition.';
    END IF;
    UPDATE Orders
        SET order_status = p_new_status
    WHERE order_id = p_order_id;
    IF p_new_status = 'READY' THEN
        INSERT INTO Delivery SET
            order_id = p_order_id,
            delivery_status = 'WAITING';
    END IF;
    COMMIT;
END$$

-- ============================================================
-- 06. Payment Management
-- ============================================================

-- Procedure 20: Record a simulated payment attempt and confirm the order on success.
DROP PROCEDURE IF EXISTS sp_process_payment$$
CREATE PROCEDURE sp_process_payment(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_order_id BIGINT UNSIGNED,
    IN p_success BOOLEAN,
    IN p_reference VARCHAR(100),
    OUT p_payment_id BIGINT UNSIGNED,
    OUT p_amount DECIMAL(30, 2)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status VARCHAR(20);
    DECLARE v_wh BIGINT UNSIGNED;
    DECLARE v_created DATETIME;
    DECLARE v_expected BIGINT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id,
        order_status,
        warehouse_id,
        created_at
    INTO v_order,
        v_status,
        v_wh,
        v_created
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF (
        SELECT 1
        FROM Orders o
        JOIN Address a ON a.address_id = o.address_id
        WHERE o.order_id = p_order_id
        AND a.customer_id = p_customer_id
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order does not belong to customer.';
    END IF;
    IF v_status <> 'CREATED' OR SYSDATE() >= DATE_ADD(v_created, INTERVAL 10 MINUTE) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order cannot be paid.';
    END IF;
    IF p_success IS NULL OR p_success NOT IN (0, 1) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid payment result.';
    END IF;
    IF (SELECT 1 FROM OrderItem WHERE order_id = p_order_id LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order is empty.';
    END IF;
    SELECT (SELECT SUM(oi.quantity * oi.unit_price)
            FROM OrderItem oi WHERE oi.order_id = o.order_id)
           + o.delivery_fee - COALESCE(oc.applied_discount, 0)
    INTO p_amount
    FROM Orders o
    LEFT JOIN OrderCampaign oc ON oc.order_id = o.order_id
    WHERE o.order_id = p_order_id;
    IF p_amount < 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid order total.';
    END IF;
    INSERT INTO Payment SET
            order_id = p_order_id,
            transaction_reference = p_reference,
            created_at = SYSDATE();
    SET p_payment_id = LAST_INSERT_ID();
    IF p_success = TRUE THEN
        IF v_wh IS NOT NULL THEN
            SELECT COUNT(DISTINCT market_product_id)
            INTO v_expected
            FROM OrderItem
            WHERE order_id = p_order_id;
            UPDATE Inventory i JOIN (
            SELECT market_product_id,
                SUM(quantity) AS qty
            FROM OrderItem
            WHERE order_id = p_order_id GROUP BY market_product_id
            ) s ON s.market_product_id = i.market_product_id AND i.warehouse_id = v_wh
                SET i.quantity = i.quantity-s.qty, i.reserved_quantity = i.reserved_quantity-s.qty
            WHERE i.reserved_quantity >= s.qty AND i.quantity >= s.qty;
            IF ROW_COUNT() <> v_expected OR v_expected = 0 THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Stock settlement failed.';
            END IF;
        END IF;
        UPDATE Payment
            SET payment_status = 'SUCCESS',
                paid_at = SYSDATE()
        WHERE payment_id = p_payment_id;
        UPDATE Orders
            SET order_status = 'CONFIRMED'
        WHERE order_id = p_order_id;
    ELSE
        UPDATE Payment
            SET payment_status = 'FAILED'
        WHERE payment_id = p_payment_id;
    END IF;
    COMMIT;
END$$

-- ============================================================
-- 07. Courier and Delivery Management
-- ============================================================

-- Procedure 21: Insert or update courier details and availability.
DROP PROCEDURE IF EXISTS sp_save_courier$$
CREATE PROCEDURE sp_save_courier(
    INOUT p_id BIGINT UNSIGNED,
    IN p_first_name VARCHAR(100),
    IN p_last_name VARCHAR(100),
    IN p_phone VARCHAR(20),
    IN p_vehicle_type VARCHAR(20),
    IN p_restaurant_id BIGINT UNSIGNED,
    IN p_is_active BOOLEAN,
    IN p_is_available BOOLEAN
)
SQL SECURITY DEFINER
save_record: BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_vehicle_type IS NULL OR p_vehicle_type NOT IN ('MOTORCYCLE', 'BICYCLE', 'CAR') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid vehicle type.';
    END IF;
    IF p_id IS NULL THEN
        INSERT INTO Courier SET
            first_name = p_first_name,
            last_name = p_last_name,
            phone = p_phone,
            vehicle_type = p_vehicle_type,
            restaurant_id = p_restaurant_id,
            is_active = p_is_active,
            is_available = p_is_available;
        SET p_id = LAST_INSERT_ID();
        COMMIT;
        LEAVE save_record;
    END IF;
    SELECT courier_id
    INTO v_id
    FROM Courier
    WHERE courier_id = p_id
    FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Record not found.';
    END IF;

    UPDATE Courier
        SET first_name = p_first_name,
            last_name = p_last_name,
            phone = p_phone,
            vehicle_type = p_vehicle_type,
            restaurant_id = p_restaurant_id,
            is_active = p_is_active,
            is_available = p_is_available
    WHERE courier_id = p_id;
    COMMIT;
END$$

-- Procedure 22: Assign an eligible courier to a waiting delivery.
DROP PROCEDURE IF EXISTS sp_assign_courier$$
CREATE PROCEDURE sp_assign_courier(
    IN p_order_id BIGINT UNSIGNED,
    IN p_courier_id BIGINT UNSIGNED,
    IN p_eta DATETIME
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status VARCHAR(20);
    DECLARE v_courier BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id, order_status
    INTO v_order, v_status
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF v_status <> 'READY' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order is not ready.';
    END IF;
    SELECT courier_id
    INTO v_courier
    FROM Courier
    WHERE courier_id = p_courier_id AND is_active = TRUE AND is_available = TRUE
    FOR UPDATE;
    IF v_courier IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Courier unavailable.';
    END IF;
    IF (
        SELECT 1
        FROM Delivery
        WHERE courier_id = v_courier
        AND delivery_status IN ('ASSIGNED', 'PICKED_UP')
        LIMIT 1) IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Courier already has an active delivery.';
    END IF;
    UPDATE Delivery
        SET courier_id = v_courier,
            delivery_status = 'ASSIGNED',
            assigned_at = SYSDATE(),
            estimated_delivery_time = p_eta
    WHERE order_id = p_order_id AND delivery_status = 'WAITING';
    IF ROW_COUNT() <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Waiting delivery not found.';
    END IF;
    COMMIT;
END$$

-- Procedure 23: Update delivery and order states in one transaction.
DROP PROCEDURE IF EXISTS sp_update_delivery_status$$
CREATE PROCEDURE sp_update_delivery_status(
    IN p_order_id BIGINT UNSIGNED,
    IN p_courier_id BIGINT UNSIGNED,
    IN p_new_status VARCHAR(20)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_courier BIGINT UNSIGNED;
    DECLARE v_delivery_status VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id
    INTO v_order
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    SELECT courier_id
    INTO v_courier
    FROM Delivery
    WHERE order_id = p_order_id;
    IF v_courier IS NULL OR p_courier_id IS NULL OR v_courier <> p_courier_id THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Delivery is not assigned to this courier.';
    END IF;
    SELECT courier_id
    INTO v_courier
    FROM Courier
    WHERE courier_id = v_courier
    FOR UPDATE;
    SELECT delivery_status
    INTO v_delivery_status
    FROM Delivery
    WHERE order_id = p_order_id
    FOR UPDATE;
    IF p_new_status IS NULL
        OR NOT (CASE v_delivery_status
            WHEN 'ASSIGNED' THEN p_new_status IN ('PICKED_UP', 'FAILED')
            WHEN 'PICKED_UP' THEN p_new_status IN ('DELIVERED', 'FAILED')
            ELSE FALSE
        END) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid delivery status transition.';
    END IF;
    UPDATE Delivery
        SET delivery_status = p_new_status,
            picked_up_at = IF(p_new_status = 'PICKED_UP', SYSDATE(), picked_up_at),
            delivered_at = IF(p_new_status = 'DELIVERED', SYSDATE(), delivered_at)
    WHERE order_id = p_order_id;
    UPDATE Orders
        SET order_status = CASE p_new_status
            WHEN 'PICKED_UP' THEN 'ON_THE_WAY'
            WHEN 'DELIVERED' THEN 'DELIVERED'
            ELSE 'DELIVERY_FAILED'
        END
    WHERE order_id = p_order_id;
    COMMIT;
END$$

-- ============================================================
-- 08. Campaign Management
-- ============================================================

-- Procedure 24: Insert or update campaign conditions and usage limits.
DROP PROCEDURE IF EXISTS sp_save_campaign$$
CREATE PROCEDURE sp_save_campaign(
    INOUT p_id BIGINT UNSIGNED,
    IN p_campaign_name VARCHAR(200),
    IN p_campaign_code VARCHAR(50),
    IN p_campaign_type VARCHAR(10),
    IN p_discount_type VARCHAR(20),
    IN p_discount_value DECIMAL(10, 2),
    IN p_minimum_order_amount DECIMAL(10, 2),
    IN p_maximum_discount DECIMAL(10, 2),
    IN p_start_date DATETIME,
    IN p_end_date DATETIME,
    IN p_usage_limit INT UNSIGNED,
    IN p_is_active BOOLEAN
)
SQL SECURITY DEFINER
save_record: BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_used BIGINT UNSIGNED;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    IF p_campaign_type IS NULL
        OR p_campaign_type NOT IN ('MARKET', 'YEMEK', 'ALL')
        OR p_discount_type IS NULL
        OR p_discount_type NOT IN ('PERCENTAGE', 'FIXED') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Invalid campaign type.';
    END IF;
    IF p_id IS NULL THEN
        INSERT INTO Campaign SET
            campaign_name = p_campaign_name,
            campaign_code = p_campaign_code,
            campaign_type = p_campaign_type,
            discount_type = p_discount_type,
            discount_value = p_discount_value,
            minimum_order_amount = p_minimum_order_amount,
            maximum_discount = p_maximum_discount,
            start_date = p_start_date,
            end_date = p_end_date,
            usage_limit = p_usage_limit,
            is_active = p_is_active;
        SET p_id = LAST_INSERT_ID();
        COMMIT;
        LEAVE save_record;
    END IF;
    SELECT campaign_id
    INTO v_id
    FROM Campaign
    WHERE campaign_id = p_id
    FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Record not found.';
    END IF;
    SELECT COUNT(*)
    INTO v_used
    FROM OrderCampaign oc
    JOIN Orders o ON o.order_id = oc.order_id
    WHERE oc.campaign_id = p_id AND o.order_status <> 'CANCELLED';
    IF p_usage_limit IS NOT NULL AND p_usage_limit < v_used THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Usage limit is below existing commitments.';
    END IF;
    UPDATE Campaign
        SET campaign_name = p_campaign_name,
            campaign_code = p_campaign_code,
            campaign_type = p_campaign_type,
            discount_type = p_discount_type,
            discount_value = p_discount_value,
            minimum_order_amount = p_minimum_order_amount,
            maximum_discount = p_maximum_discount,
            start_date = p_start_date,
            end_date = p_end_date,
            usage_limit = p_usage_limit,
            is_active = p_is_active
    WHERE campaign_id = p_id;
    COMMIT;
END$$

-- ============================================================
-- 09. Review Management
-- ============================================================

-- Procedure 25: Submit a review for a customer-owned delivered order.
DROP PROCEDURE IF EXISTS sp_submit_review$$
CREATE PROCEDURE sp_submit_review(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_order_id BIGINT UNSIGNED,
    IN p_rating TINYINT UNSIGNED,
    IN p_comment TEXT,
    OUT p_review_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id
    INTO v_order
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF (
        SELECT 1
        FROM Orders o
        JOIN Address a ON a.address_id = o.address_id
        WHERE o.order_id = p_order_id
        AND a.customer_id = p_customer_id
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order does not belong to customer.';
    END IF;
    INSERT INTO Review SET
            order_id = p_order_id,
            rating = p_rating,
            comment = p_comment;
    SET p_review_id = LAST_INSERT_ID();
    COMMIT;
END$$

-- Procedure 26: Update a review owned by the customer.
DROP PROCEDURE IF EXISTS sp_update_review$$
CREATE PROCEDURE sp_update_review(
    IN p_customer_id BIGINT UNSIGNED,
    IN p_order_id BIGINT UNSIGNED,
    IN p_rating TINYINT UNSIGNED,
    IN p_comment TEXT
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id
    INTO v_order
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF (
        SELECT 1
        FROM Orders o
        JOIN Address a ON a.address_id = o.address_id
        WHERE o.order_id = p_order_id
        AND a.customer_id = p_customer_id
        LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order does not belong to customer.';
    END IF;
    IF (SELECT 1 FROM Review WHERE order_id = p_order_id LIMIT 1) IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Review not found.';
    END IF;
    UPDATE Review
        SET rating = p_rating,
            comment = p_comment
    WHERE order_id = p_order_id;
    COMMIT;
END$$

-- ============================================================
-- 10. System - Payment Expiration
-- ============================================================

-- Procedure 27: Internal routine to cancel one expired unpaid order.
DROP PROCEDURE IF EXISTS sp_expire_order$$
CREATE PROCEDURE sp_expire_order(
    IN p_order_id BIGINT UNSIGNED
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_order BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status VARCHAR(20);
    DECLARE v_wh BIGINT UNSIGNED;
    DECLARE v_created DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SELECT order_id,
        order_status,
        warehouse_id,
        created_at
    INTO v_order,
        v_status,
        v_wh,
        v_created
    FROM Orders WHERE order_id = p_order_id
    FOR UPDATE;
    IF v_order IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order not found.';
    END IF;
    IF v_status = 'CREATED' AND SYSDATE() >= DATE_ADD(v_created, INTERVAL 10 MINUTE) THEN
        CALL sp_cancel_order_core(p_order_id);
    END IF;
    COMMIT;
END$$

-- Procedure 28: Internal batch routine to find and expire unpaid orders.
DROP PROCEDURE IF EXISTS sp_expire_orders$$
CREATE PROCEDURE sp_expire_orders(

)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_last BIGINT UNSIGNED DEFAULT 0;
    DECLARE v_next BIGINT UNSIGNED;

    REPEAT
        SELECT MIN(order_id)
        INTO v_next
        FROM Orders
        WHERE order_id > v_last AND order_status = 'CREATED'
          AND created_at <= DATE_SUB(SYSDATE(), INTERVAL 10 MINUTE);
        IF v_next IS NOT NULL THEN
            CALL sp_expire_order(v_next);
            SET v_last = v_next;
        END IF;
    UNTIL v_next IS NULL END REPEAT;
END$$

DELIMITER ;
