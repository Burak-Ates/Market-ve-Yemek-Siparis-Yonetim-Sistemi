/*
 * BIL372 | Market and Food Order Management
 * Relational schema
 * Create tables first, then attach referential constraints. Run on a new database.
 * Target: MySQL 8.0
 */

CREATE DATABASE IF NOT EXISTS order_management
    DEFAULT CHARACTER SET utf8mb4
    DEFAULT COLLATE utf8mb4_0900_ai_ci;
USE order_management;

-- Phase 1: columns, primary keys, unique keys and domain constraints.

CREATE TABLE Customer (
    customer_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(255) NOT NULL,
    phone VARCHAR(20) NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_customer_email UNIQUE (email),
    CONSTRAINT uq_customer_phone UNIQUE (phone),
    CONSTRAINT chk_customer_active CHECK (is_active BETWEEN 0 AND 1)
) ENGINE = InnoDB;

CREATE TABLE Address (
    address_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    customer_id BIGINT UNSIGNED NOT NULL,
    title VARCHAR(100) NOT NULL,
    city VARCHAR(100) NOT NULL,
    district VARCHAR(100) NOT NULL,
    address_detail TEXT NOT NULL,
    latitude DECIMAL(10, 7),
    longitude DECIMAL(10, 7),
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    default_customer_key BIGINT UNSIGNED GENERATED ALWAYS AS
        (CASE WHEN is_default = TRUE THEN customer_id ELSE NULL END) VIRTUAL,
    CONSTRAINT uq_address_one_default UNIQUE (default_customer_key),
    CONSTRAINT chk_address_default CHECK (is_default BETWEEN 0 AND 1),
    CONSTRAINT chk_address_active CHECK (is_active BETWEEN 0 AND 1),
    CONSTRAINT chk_address_active_default CHECK (is_active = TRUE OR is_default = FALSE)
) ENGINE = InnoDB;

CREATE TABLE Warehouse (
    warehouse_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    city VARCHAR(100) NOT NULL,
    district VARCHAR(100) NOT NULL,
    address_detail TEXT NOT NULL,
    latitude DECIMAL(10, 7),
    longitude DECIMAL(10, 7),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_warehouse_active CHECK (is_active BETWEEN 0 AND 1)
) ENGINE = InnoDB;

CREATE TABLE MarketCategory (
    market_category_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    parent_category_id BIGINT UNSIGNED
) ENGINE = InnoDB;

CREATE TABLE MarketProduct (
    market_product_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    market_category_id BIGINT UNSIGNED NOT NULL,
    product_name VARCHAR(200) NOT NULL,
    description TEXT,
    barcode VARCHAR(50),
    unit VARCHAR(30) NOT NULL,
    unit_price DECIMAL(10, 2) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_market_product_barcode UNIQUE (barcode),
    CONSTRAINT chk_market_product_price CHECK (unit_price > 0),
    CONSTRAINT chk_market_product_active CHECK (is_active BETWEEN 0 AND 1)
) ENGINE = InnoDB;

CREATE TABLE Inventory (
    inventory_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    warehouse_id BIGINT UNSIGNED NOT NULL,
    market_product_id BIGINT UNSIGNED NOT NULL,
    quantity INT UNSIGNED NOT NULL DEFAULT 0,
    reserved_quantity INT UNSIGNED NOT NULL DEFAULT 0,
    last_updated DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT uq_inventory_warehouse_product UNIQUE (warehouse_id, market_product_id),
    CONSTRAINT chk_inventory_reserved_quantity CHECK (reserved_quantity <= quantity)
) ENGINE = InnoDB;

CREATE TABLE Restaurant (
    restaurant_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(200) NOT NULL,
    phone VARCHAR(20) NOT NULL,
    email VARCHAR(255),
    city VARCHAR(100) NOT NULL,
    district VARCHAR(100) NOT NULL,
    address_detail TEXT NOT NULL,
    latitude DECIMAL(10, 7),
    longitude DECIMAL(10, 7),
    minimum_order_amount DECIMAL(10, 2) NOT NULL DEFAULT 0,
    estimated_prep_time INT UNSIGNED NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_open BOOLEAN NOT NULL DEFAULT FALSE,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_restaurant_minimum_order CHECK (minimum_order_amount >= 0),
    CONSTRAINT chk_restaurant_active CHECK (is_active BETWEEN 0 AND 1),
    CONSTRAINT chk_restaurant_open CHECK (is_open BETWEEN 0 AND 1),
    CONSTRAINT chk_restaurant_active_open CHECK (is_active = TRUE OR is_open = FALSE)
) ENGINE = InnoDB;

CREATE TABLE FoodCategory (
    food_category_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    parent_category_id BIGINT UNSIGNED
) ENGINE = InnoDB;

CREATE TABLE FoodItem (
    food_item_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    restaurant_id BIGINT UNSIGNED NOT NULL,
    food_category_id BIGINT UNSIGNED NOT NULL,
    food_name VARCHAR(200) NOT NULL,
    description TEXT,
    price DECIMAL(10, 2) NOT NULL,
    is_available BOOLEAN NOT NULL DEFAULT TRUE,
    preparation_time INT UNSIGNED NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_food_item_price CHECK (price > 0),
    CONSTRAINT chk_food_item_available CHECK (is_available BETWEEN 0 AND 1)
) ENGINE = InnoDB;

CREATE TABLE Cart (
    cart_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    customer_id BIGINT UNSIGNED NOT NULL,
    cart_type ENUM('MARKET', 'YEMEK') GENERATED ALWAYS AS
        (CASE WHEN warehouse_id IS NOT NULL THEN 'MARKET' ELSE 'YEMEK' END) VIRTUAL,
    warehouse_id BIGINT UNSIGNED,
    restaurant_id BIGINT UNSIGNED,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT uq_cart_customer_type UNIQUE (customer_id, cart_type),
    CONSTRAINT chk_cart_type_source CHECK (
        (warehouse_id IS NOT NULL) XOR (restaurant_id IS NOT NULL)
    )
) ENGINE = InnoDB;

CREATE TABLE CartItem (
    cart_item_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    cart_id BIGINT UNSIGNED NOT NULL,
    market_product_id BIGINT UNSIGNED,
    food_item_id BIGINT UNSIGNED,
    quantity INT UNSIGNED NOT NULL DEFAULT 1,
    added_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_cart_item_market_product UNIQUE (cart_id, market_product_id),
    CONSTRAINT uq_cart_item_food UNIQUE (cart_id, food_item_id),
    CONSTRAINT chk_cart_item_quantity CHECK (quantity > 0),
    CONSTRAINT chk_cart_item_product_type CHECK (
        (market_product_id IS NOT NULL)
        XOR (food_item_id IS NOT NULL)
    )
) ENGINE = InnoDB;

CREATE TABLE Orders (
    order_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    address_id BIGINT UNSIGNED NOT NULL,
    warehouse_id BIGINT UNSIGNED,
    restaurant_id BIGINT UNSIGNED,
    order_status ENUM(
        'CREATED',
        'CONFIRMED',
        'PREPARING',
        'READY',
        'ON_THE_WAY',
        'DELIVERED',
        'CANCELLED',
        'DELIVERY_FAILED'
    ) NOT NULL DEFAULT 'CREATED',
    delivery_fee DECIMAL(10, 2) NOT NULL DEFAULT 0,
    delivery_address_snapshot TEXT NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT chk_orders_delivery_fee CHECK (delivery_fee >= 0),
    CONSTRAINT chk_orders_source CHECK (
        (warehouse_id IS NOT NULL)
        XOR (restaurant_id IS NOT NULL)
    )
) ENGINE = InnoDB;

CREATE TABLE OrderItem (
    order_item_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT UNSIGNED NOT NULL,
    market_product_id BIGINT UNSIGNED,
    food_item_id BIGINT UNSIGNED,
    product_name_snapshot VARCHAR(200) NOT NULL,
    quantity INT UNSIGNED NOT NULL,
    unit_price DECIMAL(10, 2) NOT NULL,
    CONSTRAINT chk_order_item_quantity CHECK (quantity > 0),
    CONSTRAINT chk_order_item_price CHECK (unit_price >= 0),
    CONSTRAINT chk_order_item_product_type CHECK (
        (market_product_id IS NOT NULL)
        XOR (food_item_id IS NOT NULL)
    )
) ENGINE = InnoDB;

CREATE TABLE Payment (
    payment_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT UNSIGNED NOT NULL,
    payment_status ENUM('PENDING', 'SUCCESS', 'FAILED', 'REFUNDED') NOT NULL DEFAULT 'PENDING',
    transaction_reference VARCHAR(100),
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    paid_at DATETIME,
    charged_order_key BIGINT UNSIGNED GENERATED ALWAYS AS
        (CASE WHEN payment_status IN ('SUCCESS', 'REFUNDED') THEN order_id ELSE NULL END) VIRTUAL,
    CONSTRAINT uq_payment_one_charge UNIQUE (charged_order_key),
    CONSTRAINT uq_payment_transaction_reference UNIQUE (transaction_reference),
    CONSTRAINT chk_payment_paid_at CHECK (
        (payment_status IN ('SUCCESS', 'REFUNDED') AND paid_at IS NOT NULL)
        OR (payment_status IN ('PENDING', 'FAILED') AND paid_at IS NULL)
    ),
    CONSTRAINT chk_payment_time CHECK (paid_at IS NULL OR paid_at >= created_at)
) ENGINE = InnoDB;

CREATE TABLE OrderStatusHistory (
    history_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT UNSIGNED NOT NULL,
    old_status ENUM(
        'CREATED',
        'CONFIRMED',
        'PREPARING',
        'READY',
        'ON_THE_WAY',
        'DELIVERED',
        'CANCELLED',
        'DELIVERY_FAILED'
    ),
    new_status ENUM(
        'CREATED',
        'CONFIRMED',
        'PREPARING',
        'READY',
        'ON_THE_WAY',
        'DELIVERED',
        'CANCELLED',
        'DELIVERY_FAILED'
    ) NOT NULL,
    changed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    note VARCHAR(500),
    CONSTRAINT chk_history_status_change CHECK (
        (old_status IS NULL AND new_status = 'CREATED')
        OR (old_status IS NOT NULL AND new_status <> 'CREATED' AND old_status <> new_status)
    )
) ENGINE = InnoDB;

CREATE TABLE Courier (
    courier_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    phone VARCHAR(20) NOT NULL,
    vehicle_type ENUM('MOTORCYCLE', 'BICYCLE', 'CAR') NOT NULL,
    restaurant_id BIGINT UNSIGNED,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_available BOOLEAN NOT NULL DEFAULT TRUE,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_courier_phone UNIQUE (phone),
    CONSTRAINT chk_courier_active CHECK (is_active BETWEEN 0 AND 1),
    CONSTRAINT chk_courier_available CHECK (is_available BETWEEN 0 AND 1),
    CONSTRAINT chk_courier_active_available CHECK (is_active = TRUE OR is_available = FALSE)
) ENGINE = InnoDB;

CREATE TABLE Delivery (
    delivery_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT UNSIGNED NOT NULL,
    courier_id BIGINT UNSIGNED,
    delivery_status ENUM(
        'WAITING',
        'ASSIGNED',
        'PICKED_UP',
        'DELIVERED',
        'FAILED'
    ) NOT NULL DEFAULT 'WAITING',
    assigned_at DATETIME,
    picked_up_at DATETIME,
    delivered_at DATETIME,
    estimated_delivery_time DATETIME,
    active_courier_key BIGINT UNSIGNED GENERATED ALWAYS AS
        (CASE WHEN delivery_status IN ('ASSIGNED', 'PICKED_UP') THEN courier_id ELSE NULL END) VIRTUAL,
    CONSTRAINT uq_delivery_one_active UNIQUE (active_courier_key),
    CONSTRAINT uq_delivery_order UNIQUE (order_id),
    CONSTRAINT chk_delivery_assignment CHECK (
        (delivery_status = 'WAITING' AND courier_id IS NULL AND assigned_at IS NULL)
        OR (delivery_status IN ('ASSIGNED', 'PICKED_UP', 'DELIVERED') AND courier_id IS NOT NULL AND assigned_at IS NOT NULL)
        OR delivery_status = 'FAILED'
    ),
    CONSTRAINT chk_delivery_pickup_time CHECK (
        picked_up_at IS NULL
        OR (assigned_at IS NOT NULL AND picked_up_at >= assigned_at)
    ),
    CONSTRAINT chk_delivery_completion_time CHECK (
        delivered_at IS NULL
        OR (picked_up_at IS NOT NULL AND delivered_at >= picked_up_at)
    ),
    CONSTRAINT chk_delivery_status_time CHECK (
        (delivery_status IN ('WAITING', 'ASSIGNED') AND picked_up_at IS NULL AND delivered_at IS NULL)
        OR (delivery_status = 'PICKED_UP' AND picked_up_at IS NOT NULL AND delivered_at IS NULL)
        OR (delivery_status = 'DELIVERED' AND delivered_at IS NOT NULL)
        OR (delivery_status = 'FAILED' AND delivered_at IS NULL)
    ),
    CONSTRAINT chk_delivery_courier_time CHECK (
        (courier_id IS NULL AND assigned_at IS NULL)
        OR (courier_id IS NOT NULL AND assigned_at IS NOT NULL)
    )
) ENGINE = InnoDB;

CREATE TABLE Campaign (
    campaign_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    campaign_name VARCHAR(200) NOT NULL,
    campaign_code VARCHAR(50) NOT NULL,
    campaign_type ENUM('MARKET', 'YEMEK', 'ALL') NOT NULL,
    discount_type ENUM('PERCENTAGE', 'FIXED') NOT NULL,
    discount_value DECIMAL(10, 2) NOT NULL,
    minimum_order_amount DECIMAL(10, 2) NOT NULL DEFAULT 0,
    maximum_discount DECIMAL(10, 2),
    start_date DATETIME NOT NULL,
    end_date DATETIME NOT NULL,
    usage_limit INT UNSIGNED,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_campaign_code UNIQUE (campaign_code),
    CONSTRAINT chk_campaign_discount_value CHECK (discount_value > 0),
    CONSTRAINT chk_campaign_percentage CHECK (
        discount_type <> 'PERCENTAGE'
        OR discount_value <= 100
    ),
    CONSTRAINT chk_campaign_minimum_order CHECK (minimum_order_amount >= 0),
    CONSTRAINT chk_campaign_maximum_discount CHECK (maximum_discount >= 0),
    CONSTRAINT chk_campaign_dates CHECK (end_date > start_date),
    CONSTRAINT chk_campaign_active CHECK (is_active BETWEEN 0 AND 1)
) ENGINE = InnoDB;

CREATE TABLE OrderCampaign (
    order_campaign_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT UNSIGNED NOT NULL,
    campaign_id BIGINT UNSIGNED NOT NULL,
    applied_discount DECIMAL(10, 2) NOT NULL,
    applied_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_order_campaign_order UNIQUE (order_id),
    CONSTRAINT chk_order_campaign_discount CHECK (applied_discount >= 0)
) ENGINE = InnoDB;

CREATE TABLE Review (
    review_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT UNSIGNED NOT NULL,
    rating TINYINT UNSIGNED NOT NULL,
    comment TEXT,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_review_order UNIQUE (order_id),
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5)
) ENGINE = InnoDB;

-- Phase 2: referential integrity (all parent tables now exist).

ALTER TABLE Address
    ADD CONSTRAINT fk_address_customer FOREIGN KEY (customer_id)
        REFERENCES Customer(customer_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE MarketCategory
    ADD CONSTRAINT fk_market_category_parent FOREIGN KEY (parent_category_id)
        REFERENCES MarketCategory(market_category_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE MarketProduct
    ADD CONSTRAINT fk_market_product_category FOREIGN KEY (market_category_id)
        REFERENCES MarketCategory(market_category_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE Inventory
    ADD CONSTRAINT fk_inventory_warehouse FOREIGN KEY (warehouse_id)
        REFERENCES Warehouse(warehouse_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_inventory_market_product FOREIGN KEY (market_product_id)
        REFERENCES MarketProduct(market_product_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE FoodCategory
    ADD CONSTRAINT fk_food_category_parent FOREIGN KEY (parent_category_id)
        REFERENCES FoodCategory(food_category_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE FoodItem
    ADD CONSTRAINT fk_food_item_restaurant FOREIGN KEY (restaurant_id)
        REFERENCES Restaurant(restaurant_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_food_item_category FOREIGN KEY (food_category_id)
        REFERENCES FoodCategory(food_category_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE Cart
    ADD CONSTRAINT fk_cart_customer FOREIGN KEY (customer_id)
        REFERENCES Customer(customer_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_cart_warehouse FOREIGN KEY(warehouse_id)
        REFERENCES Warehouse(warehouse_id),
    ADD CONSTRAINT fk_cart_restaurant FOREIGN KEY (restaurant_id)
        REFERENCES Restaurant(restaurant_id);

ALTER TABLE CartItem
    ADD CONSTRAINT fk_cart_item_cart FOREIGN KEY (cart_id)
        REFERENCES Cart(cart_id)
        ON DELETE CASCADE
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_cart_item_market_product FOREIGN KEY (market_product_id)
        REFERENCES MarketProduct(market_product_id),
    ADD CONSTRAINT fk_cart_item_food FOREIGN KEY (food_item_id)
        REFERENCES FoodItem(food_item_id);

ALTER TABLE Orders
    ADD CONSTRAINT fk_orders_address FOREIGN KEY (address_id)
        REFERENCES Address(address_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_orders_warehouse FOREIGN KEY (warehouse_id)
        REFERENCES Warehouse(warehouse_id),
    ADD CONSTRAINT fk_orders_restaurant FOREIGN KEY (restaurant_id)
        REFERENCES Restaurant(restaurant_id);

ALTER TABLE OrderItem
    ADD CONSTRAINT fk_order_item_order FOREIGN KEY (order_id)
        REFERENCES Orders(order_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_order_item_market_product FOREIGN KEY (market_product_id)
        REFERENCES MarketProduct(market_product_id),
    ADD CONSTRAINT fk_order_item_food FOREIGN KEY (food_item_id)
        REFERENCES FoodItem(food_item_id);

ALTER TABLE Payment
    ADD CONSTRAINT fk_payment_order FOREIGN KEY (order_id)
        REFERENCES Orders(order_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE OrderStatusHistory
    ADD CONSTRAINT fk_order_status_history_order FOREIGN KEY (order_id)
        REFERENCES Orders(order_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE Courier
    ADD CONSTRAINT fk_courier_restaurant FOREIGN KEY (restaurant_id)
        REFERENCES Restaurant(restaurant_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE Delivery
    ADD CONSTRAINT fk_delivery_order FOREIGN KEY (order_id)
        REFERENCES Orders(order_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_delivery_courier FOREIGN KEY (courier_id)
        REFERENCES Courier(courier_id);

ALTER TABLE OrderCampaign
    ADD CONSTRAINT fk_order_campaign_order FOREIGN KEY (order_id)
        REFERENCES Orders(order_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    ADD CONSTRAINT fk_order_campaign_campaign FOREIGN KEY (campaign_id)
        REFERENCES Campaign(campaign_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;

ALTER TABLE Review
    ADD CONSTRAINT fk_review_order FOREIGN KEY (order_id)
        REFERENCES Orders(order_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT;
