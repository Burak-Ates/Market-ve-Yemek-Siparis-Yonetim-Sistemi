-- 09 | Integration tests. Run ONLY on a disposable database after 01-04.
-- Stored procedures commit their own transactions. Fixtures will remain in the test DB.
USE order_management;
DROP TEMPORARY TABLE IF EXISTS test_results;
CREATE TEMPORARY TABLE test_results (test_name VARCHAR(150), passed BOOLEAN, details VARCHAR(255));
DELIMITER $$
DROP PROCEDURE IF EXISTS sp_run_integration_tests$$
CREATE PROCEDURE sp_run_integration_tests()
SQL SECURITY INVOKER
BEGIN
    DECLARE v_tag VARCHAR(32) DEFAULT REPLACE(UUID(),'-','');
    DECLARE c1 BIGINT UNSIGNED;
    DECLARE c2 BIGINT UNSIGNED;
    DECLARE a1 BIGINT UNSIGNED;
    DECLARE a2 BIGINT UNSIGNED;
    DECLARE w BIGINT UNSIGNED;
    DECLARE mc BIGINT UNSIGNED;
    DECLARE mp BIGINT UNSIGNED;
    DECLARE inv BIGINT UNSIGNED;
    DECLARE cart BIGINT UNSIGNED;
    DECLARE cart2 BIGINT UNSIGNED;
    DECLARE r1 BIGINT UNSIGNED;
    DECLARE r2 BIGINT UNSIGNED;
    DECLARE fc BIGINT UNSIGNED;
    DECLARE fi BIGINT UNSIGNED;
    DECLARE fc_cart BIGINT UNSIGNED;
    DECLARE cp BIGINT UNSIGNED;
    DECLARE o1 BIGINT UNSIGNED;
    DECLARE o2 BIGINT UNSIGNED;
    DECLARE o3 BIGINT UNSIGNED;
    DECLARE expired BIGINT UNSIGNED;
    DECLARE paid BIGINT UNSIGNED;
    DECLARE courier BIGINT UNSIGNED;
    DECLARE review_id_out BIGINT UNSIGNED;
    DECLARE amt DECIMAL(30,2);
    DECLARE before_orders BIGINT;
    DECLARE before_reserved BIGINT;
    DECLARE v_err INT DEFAULT 0;
    DECLARE v_message VARCHAR(255);

    -- Fixtures use unique identifiers and known stock.
    INSERT INTO Customer(first_name,last_name,email,phone,password_hash)
    VALUES ('Test','One',CONCAT(v_tag,'1@example.invalid'),CONCAT('T1',LEFT(v_tag,18)),'!test-no-login');
    SET c1=LAST_INSERT_ID();
    INSERT INTO Customer(first_name,last_name,email,phone,password_hash)
    VALUES ('Test','Two',CONCAT(v_tag,'2@example.invalid'),CONCAT('T2',LEFT(v_tag,18)),'!test-no-login');
    SET c2=LAST_INSERT_ID();
    INSERT INTO Address(customer_id,title,city,district,address_detail,is_default)
    VALUES(c1,'Ev','Ankara','Merkez','Test 1',TRUE);
    SET a1=LAST_INSERT_ID();
    INSERT INTO Address(customer_id,title,city,district,address_detail,is_default)
    VALUES(c2,'Ev','Ankara','Merkez','Test 2',TRUE);
    SET a2=LAST_INSERT_ID();
    INSERT INTO Warehouse(name,city,district,address_detail) VALUES('Test warehouse','Ankara','Merkez','Test');
    SET w=LAST_INSERT_ID();
    INSERT INTO MarketCategory(name) VALUES('Test category'); SET mc=LAST_INSERT_ID();
    INSERT INTO MarketProduct(market_category_id,product_name,unit,unit_price) VALUES(mc,'Test product','adet',20);
    SET mp=LAST_INSERT_ID();
    INSERT INTO Inventory(warehouse_id,market_product_id,quantity) VALUES(w,mp,100); SET inv=LAST_INSERT_ID();
    INSERT INTO Restaurant(name,phone,city,district,address_detail,estimated_prep_time,is_open)
    VALUES('Test r1','test','Ankara','Merkez','Test',20,TRUE); SET r1=LAST_INSERT_ID();
    INSERT INTO Restaurant(name,phone,city,district,address_detail,estimated_prep_time,is_open)
    VALUES('Test r2','test','Ankara','Merkez','Test',20,TRUE); SET r2=LAST_INSERT_ID();
    INSERT INTO FoodCategory(name) VALUES('Test food category'); SET fc=LAST_INSERT_ID();
    INSERT INTO FoodItem(restaurant_id,food_category_id,food_name,price,preparation_time)
    VALUES(r2,fc,'Test food',30,15); SET fi=LAST_INSERT_ID();
    INSERT INTO Campaign(campaign_name,campaign_code,campaign_type,discount_type,discount_value,start_date,end_date,usage_limit)
    VALUES('Test campaign',v_tag,'ALL','FIXED',5,NOW()-INTERVAL 1 DAY,NOW()+INTERVAL 1 DAY,1);
    SET cp=LAST_INSERT_ID();
    INSERT INTO Courier(first_name,last_name,phone,vehicle_type)
    VALUES('Test','Courier',CONCAT('TK',LEFT(v_tag,18)),'BICYCLE'); SET courier=LAST_INSERT_ID();
    COMMIT;
    CALL sp_set_cart_source(c1,'MARKET',w,cart);
    CALL sp_set_cart_source(c2,'MARKET',w,cart2);
    CALL sp_set_cart_source(c1,'YEMEK',r1,fc_cart);

    -- K1 duplicate default address
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        INSERT INTO Address(customer_id,title,city,district,address_detail,is_default) VALUES(c1,'Other','Ankara','Merkez','Test',TRUE);
    END;
    INSERT INTO test_results VALUES ('K1 duplicate default address', v_err=1062 AND (TRUE), CONCAT(v_err, ': ', v_message));

    -- K3 stock constraint
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        UPDATE Inventory SET reserved_quantity=101 WHERE inventory_id=inv;
    END;
    INSERT INTO test_results VALUES ('K3 stock constraint', v_err=3819 AND (TRUE), CONCAT(v_err, ': ', v_message));

    -- K5 duplicate cart
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        INSERT INTO Cart(customer_id,warehouse_id) VALUES(c1,w);
    END;
    INSERT INTO test_results VALUES ('K5 duplicate cart', v_err=1062 AND (TRUE), CONCAT(v_err, ': ', v_message));

    -- K6 foreign restaurant item
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        INSERT INTO CartItem(cart_id,food_item_id,quantity) VALUES(fc_cart,fi,1);
    END;
    INSERT INTO test_results VALUES ('K6 foreign restaurant item', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));

    -- Negative product price
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        UPDATE MarketProduct SET unit_price=-1 WHERE market_product_id=mp;
    END;
    INSERT INTO test_results VALUES ('Negative product price', v_err=3819 AND (TRUE), CONCAT(v_err, ': ', v_message));
    CALL sp_add_cart_item(c1,cart,mp,NULL,2);

    -- Reject foreign address
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_create_order(c1,cart,a2,10,NULL,o1);
    END;
    INSERT INTO test_results VALUES ('Reject foreign address', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));
    -- Stock failure after order header insertion must roll back the whole checkout.
    CALL sp_set_inventory_quantity(w,mp,0);
    SELECT COUNT(*) INTO before_orders FROM Orders WHERE address_id=a1;

    -- K3 stock shortage rolls back checkout
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_create_order(c1,cart,a1,10,NULL,o1);
    END;
    INSERT INTO test_results VALUES ('K3 stock shortage rolls back checkout', v_err=1644 AND ((SELECT COUNT(*) FROM Orders WHERE address_id=a1)=before_orders AND (SELECT reserved_quantity FROM Inventory WHERE inventory_id=inv)=0 AND (SELECT COUNT(*) FROM CartItem WHERE cart_id=cart)=1), CONCAT(v_err, ': ', v_message));
    CALL sp_set_inventory_quantity(w,mp,100);
    CALL sp_create_order(c1,cart,a1,10,v_tag,o1);
    INSERT INTO test_results VALUES ('K7 checkout snapshots and reservation',
        (SELECT COUNT(*) FROM OrderItem WHERE order_id=o1)=1
        AND (SELECT reserved_quantity FROM Inventory WHERE inventory_id=inv)=2
        AND (SELECT total_amount FROM vw_order_totals WHERE order_id=o1)=45, 'Expected 2 x 20 + 10 - 5');
    CALL sp_add_cart_item(c2,cart2,mp,NULL,1);
    SELECT COUNT(*) INTO before_orders FROM Orders WHERE address_id=a2;
    SELECT reserved_quantity INTO before_reserved FROM Inventory WHERE inventory_id=inv;

    -- K10 campaign limit and rollback
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_create_order(c2,cart2,a2,10,v_tag,o2);
    END;
    INSERT INTO test_results VALUES ('K10 campaign limit and rollback', v_err=1644 AND ((SELECT COUNT(*) FROM Orders WHERE address_id=a2)=before_orders AND (SELECT reserved_quantity FROM Inventory WHERE inventory_id=inv)=before_reserved AND (SELECT COUNT(*) FROM CartItem WHERE cart_id=cart2)=1), CONCAT(v_err, ': ', v_message));

    -- K13 cannot review unpaid order
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_submit_review(c1,o1,5,NULL,review_id_out);
    END;
    INSERT INTO test_results VALUES ('K13 cannot review unpaid order', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));

    -- Invalid state transition
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        UPDATE Orders SET order_status='DELIVERED' WHERE order_id=o1;
    END;
    INSERT INTO test_results VALUES ('Invalid state transition', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));
    CALL sp_process_payment(c1,o1,FALSE,CONCAT(v_tag,'-fail'),paid,amt);
    CALL sp_process_payment(c1,o1,TRUE,CONCAT(v_tag,'-success'),paid,amt);
    INSERT INTO test_results VALUES ('K8 payment confirms and settles stock',
        (SELECT order_status FROM Orders WHERE order_id=o1)='CONFIRMED'
        AND (SELECT quantity FROM Inventory WHERE inventory_id=inv)=98
        AND (SELECT reserved_quantity FROM Inventory WHERE inventory_id=inv)=0
        AND (SELECT COUNT(*) FROM Payment WHERE order_id=o1 AND payment_status='SUCCESS')=1
        AND amt=45, 'Failed attempt then successful attempt');

    -- K8 second successful payment
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_process_payment(c1,o1,TRUE,CONCAT(v_tag,'-duplicate'),paid,amt);
    END;
    INSERT INTO test_results VALUES ('K8 second successful payment', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));
    CALL sp_advance_order_preparation(o1,'PREPARING');

    -- K12 cancel after preparation
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_cancel_order(c1,o1);
    END;
    INSERT INTO test_results VALUES ('K12 cancel after preparation', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));
    CALL sp_advance_order_preparation(o1,'READY');
    CALL sp_assign_courier(o1,courier,NOW()+INTERVAL 30 MINUTE);
    CALL sp_create_order(c2,cart2,a2,10,NULL,o2);
    CALL sp_process_payment(c2,o2,TRUE,CONCAT(v_tag,'-success2'),paid,amt);
    CALL sp_advance_order_preparation(o2,'PREPARING');
    CALL sp_advance_order_preparation(o2,'READY');

    -- K11 double courier assignment
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_assign_courier(o2,courier,NOW()+INTERVAL 30 MINUTE);
    END;
    INSERT INTO test_results VALUES ('K11 double courier assignment', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));

    -- K11 active courier unique index
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        UPDATE Delivery SET courier_id=courier,delivery_status='ASSIGNED',assigned_at=NOW() WHERE order_id=o2;
    END;
    INSERT INTO test_results VALUES ('K11 active courier unique index', v_err=1062 AND (TRUE), CONCAT(v_err, ': ', v_message));
    CALL sp_update_delivery_status(o1,courier,'PICKED_UP');
    CALL sp_update_delivery_status(o1,courier,'DELIVERED');
    CALL sp_submit_review(c1,o1,5,'Test delivered',review_id_out);
    INSERT INTO test_results VALUES ('K11/K13 delivery and review',
        (SELECT order_status FROM Orders WHERE order_id=o1)='DELIVERED'
        AND (SELECT COUNT(*) FROM Review WHERE order_id=o1)=1
        AND (SELECT COUNT(*) FROM OrderStatusHistory WHERE order_id=o1)=6, 'Full lifecycle');

    -- K13 duplicate review
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_submit_review(c1,o1,5,NULL,review_id_out);
    END;
    INSERT INTO test_results VALUES ('K13 duplicate review', v_err=1062 AND (TRUE), CONCAT(v_err, ': ', v_message));
    CALL sp_assign_courier(o2,courier,NOW()+INTERVAL 30 MINUTE);
    CALL sp_update_delivery_status(o2,courier,'FAILED');
    -- Confirmed cancellation returns inventory and refunds the simulated charge.
    CALL sp_add_cart_item(c1,cart,mp,NULL,1);
    CALL sp_create_order(c1,cart,a1,0,NULL,o3);
    CALL sp_process_payment(c1,o3,TRUE,CONCAT(v_tag,'-success3'),paid,amt);
    SELECT quantity INTO before_reserved FROM Inventory WHERE inventory_id=inv;
    CALL sp_cancel_order(c1,o3);
    INSERT INTO test_results VALUES ('K12 confirmed cancellation/refund',
        (SELECT order_status FROM Orders WHERE order_id=o3)='CANCELLED'
        AND (SELECT COUNT(*) FROM Payment WHERE order_id=o3 AND payment_status='REFUNDED')=1
        AND (SELECT quantity FROM Inventory WHERE inventory_id=inv)=before_reserved+1, 'Refund and restock');
    -- Direct DML stress of the unique charge rule, isolated by rollback.
    CALL sp_add_cart_item(c1,cart,mp,NULL,1);
    CALL sp_create_order(c1,cart,a1,0,NULL,o3);
    START TRANSACTION;
    INSERT INTO Payment(order_id,transaction_reference) VALUES(o3,CONCAT(v_tag,'-direct1'));
    INSERT INTO Payment(order_id,transaction_reference) VALUES(o3,CONCAT(v_tag,'-direct2'));
    UPDATE Payment SET payment_status='SUCCESS',paid_at=SYSDATE()
    WHERE transaction_reference=CONCAT(v_tag,'-direct1');
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        UPDATE Payment SET payment_status='SUCCESS',paid_at=SYSDATE()
        WHERE transaction_reference=CONCAT(v_tag,'-direct2');
    END;
    ROLLBACK;
    INSERT INTO test_results VALUES ('K8 unique charge under direct DML',v_err=1062,CONCAT(v_err, ': ',v_message));
    CALL sp_cancel_order(c1,o3);
    -- Construct a valid CREATED order that has already passed the payment window.
    INSERT INTO Orders(address_id,warehouse_id,delivery_address_snapshot,created_at,updated_at)
    VALUES(a1,w,'Test 1',NOW()-INTERVAL 11 MINUTE,NOW()-INTERVAL 11 MINUTE);
    SET expired=LAST_INSERT_ID();
    INSERT INTO OrderItem(order_id,market_product_id,product_name_snapshot,quantity,unit_price)
    VALUES(expired,mp,'Test product',1,20);
    UPDATE Inventory SET reserved_quantity=reserved_quantity+1 WHERE inventory_id=inv;
    COMMIT;

    -- K9 late payment rejected
    SET v_err=0, v_message='No error';
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_err=MYSQL_ERRNO, v_message=MESSAGE_TEXT;
        CALL sp_process_payment(c1,expired,TRUE,CONCAT(v_tag,'-late'),paid,amt);
    END;
    INSERT INTO test_results VALUES ('K9 late payment rejected', v_err=1644 AND (TRUE), CONCAT(v_err, ': ', v_message));
    CALL sp_expire_order(expired);
    INSERT INTO test_results VALUES ('K9 expiry releases reservation',
        (SELECT order_status FROM Orders WHERE order_id=expired)='CANCELLED'
        AND (SELECT reserved_quantity FROM Inventory WHERE inventory_id=inv)=0, 'Explicit expiry call');
    COMMIT;
END$$
DELIMITER ;
CALL sp_run_integration_tests();
SELECT test_name, IF(passed,'PASS','FAIL') AS result, details FROM test_results;
SELECT COUNT(*) AS total, SUM(passed=TRUE) AS passed, SUM(passed=FALSE OR passed IS NULL) AS failed FROM test_results;
DROP PROCEDURE sp_run_integration_tests;
DROP TEMPORARY TABLE test_results;
-- Concurrency tests require separate connections: see README for the manual protocol.
