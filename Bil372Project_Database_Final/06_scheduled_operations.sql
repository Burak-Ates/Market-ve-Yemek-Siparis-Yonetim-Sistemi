-- 06 | Run after data import, validation and routine installation.
USE order_management;
CREATE EVENT IF NOT EXISTS ev_expire_unpaid_orders
    ON SCHEDULE EVERY 1 MINUTE
    ON COMPLETION PRESERVE
    ENABLE
    DO CALL sp_expire_orders();
-- The following statements are deliberately opt-in (server-wide privilege required):
-- SET GLOBAL event_scheduler = ON;
-- ALTER EVENT ev_expire_unpaid_orders ENABLE;
-- With event_scheduler ON, expiry is processed on the next tick; payment rejects at 10 minutes.
-- For an isolated benchmark or test, use ALTER EVENT ev_expire_unpaid_orders DISABLE;
-- Re-enable afterward.
SELECT @@GLOBAL.event_scheduler AS scheduler_state;
SHOW EVENTS FROM order_management;
