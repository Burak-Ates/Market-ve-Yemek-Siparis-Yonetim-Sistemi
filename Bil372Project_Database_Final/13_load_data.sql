-- 13 | Bulk load of the synthetic data (LOAD DATA LOCAL INFILE).
-- Run right after 01_database_setup.sql and 11_bulk_data_generator.py,
-- BEFORE 02_business_rules.sql (the triggers reject historical order states).
--
-- Run from the folder that CONTAINS the data/ directory:
--   mysql --local-infile=1 -u root -p < 13_load_data.sql
-- The server must allow it once:  SET GLOBAL local_infile = 1;
-- DBeaver: connection > Driver properties > allowLoadLocalInfile = true
--          (or use the mysql command line, which is simpler for 3.6 million rows).
--
-- Generated/virtual columns (Address.default_customer_key, Cart.cart_type,
-- Payment.charged_order_key, Delivery.active_courier_key) are NOT loaded.

USE order_management;
SET SESSION foreign_key_checks = 0;
SET SESSION unique_checks = 0;

LOAD DATA LOCAL INFILE 'data/Customer.csv'
    INTO TABLE Customer
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (customer_id, first_name, last_name, email, phone, password_hash, created_at, is_active);
SELECT 'Customer' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Address.csv'
    INTO TABLE Address
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (address_id, customer_id, title, city, district, address_detail, latitude, longitude, is_default, is_active);
SELECT 'Address' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Warehouse.csv'
    INTO TABLE Warehouse
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (warehouse_id, name, city, district, address_detail, latitude, longitude, is_active, created_at);
SELECT 'Warehouse' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/MarketCategory.csv'
    INTO TABLE MarketCategory
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (market_category_id, name, description, parent_category_id);
SELECT 'MarketCategory' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/MarketProduct.csv'
    INTO TABLE MarketProduct
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (market_product_id, market_category_id, product_name, description, barcode, unit, unit_price, is_active, created_at);
SELECT 'MarketProduct' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Inventory.csv'
    INTO TABLE Inventory
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (inventory_id, warehouse_id, market_product_id, quantity, reserved_quantity, last_updated);
SELECT 'Inventory' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Restaurant.csv'
    INTO TABLE Restaurant
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (restaurant_id, name, phone, email, city, district, address_detail, latitude, longitude, minimum_order_amount, estimated_prep_time, is_active, is_open, created_at);
SELECT 'Restaurant' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/FoodCategory.csv'
    INTO TABLE FoodCategory
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (food_category_id, name, description, parent_category_id);
SELECT 'FoodCategory' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/FoodItem.csv'
    INTO TABLE FoodItem
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (food_item_id, restaurant_id, food_category_id, food_name, description, price, is_available, preparation_time, created_at);
SELECT 'FoodItem' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Courier.csv'
    INTO TABLE Courier
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (courier_id, first_name, last_name, phone, vehicle_type, restaurant_id, is_active, is_available, created_at);
SELECT 'Courier' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Campaign.csv'
    INTO TABLE Campaign
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (campaign_id, campaign_name, campaign_code, campaign_type, discount_type, discount_value, minimum_order_amount, maximum_discount, start_date, end_date, usage_limit, is_active);
SELECT 'Campaign' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Cart.csv'
    INTO TABLE Cart
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (cart_id, customer_id, warehouse_id, restaurant_id, created_at, updated_at);
SELECT 'Cart' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/CartItem.csv'
    INTO TABLE CartItem
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (cart_item_id, cart_id, market_product_id, food_item_id, quantity, added_at);
SELECT 'CartItem' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Orders.csv'
    INTO TABLE Orders
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (order_id, address_id, warehouse_id, restaurant_id, order_status, delivery_fee, delivery_address_snapshot, created_at, updated_at);
SELECT 'Orders' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/OrderItem.csv'
    INTO TABLE OrderItem
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (order_item_id, order_id, market_product_id, food_item_id, product_name_snapshot, quantity, unit_price);
SELECT 'OrderItem' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Payment.csv'
    INTO TABLE Payment
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (payment_id, order_id, payment_status, transaction_reference, created_at, paid_at);
SELECT 'Payment' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/OrderStatusHistory.csv'
    INTO TABLE OrderStatusHistory
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (history_id, order_id, old_status, new_status, changed_at, note);
SELECT 'OrderStatusHistory' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Delivery.csv'
    INTO TABLE Delivery
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (delivery_id, order_id, courier_id, delivery_status, assigned_at, picked_up_at, delivered_at, estimated_delivery_time);
SELECT 'Delivery' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/OrderCampaign.csv'
    INTO TABLE OrderCampaign
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (order_campaign_id, order_id, campaign_id, applied_discount, applied_at);
SELECT 'OrderCampaign' AS loaded_table, ROW_COUNT() AS rows_loaded;

LOAD DATA LOCAL INFILE 'data/Review.csv'
    INTO TABLE Review
    CHARACTER SET utf8mb4
    FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '\\'
    LINES TERMINATED BY '\n'
    (review_id, order_id, rating, comment, created_at);
SELECT 'Review' AS loaded_table, ROW_COUNT() AS rows_loaded;

SET SESSION unique_checks = 1;
SET SESSION foreign_key_checks = 1;

ANALYZE TABLE Customer, Address, MarketProduct, Inventory, FoodItem, Courier, Cart, CartItem,
              Orders, OrderItem, Payment, OrderStatusHistory, Delivery, OrderCampaign, Review;

-- Quick sanity check; then run 12_integrity_audit.sql (every violation_count must be 0).
SELECT 'Orders' AS table_name, COUNT(*) AS row_count FROM Orders
UNION ALL SELECT 'OrderItem', COUNT(*) FROM OrderItem
UNION ALL SELECT 'Payment', COUNT(*) FROM Payment
UNION ALL SELECT 'OrderStatusHistory', COUNT(*) FROM OrderStatusHistory
UNION ALL SELECT 'Delivery', COUNT(*) FROM Delivery;
