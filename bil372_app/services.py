"""Business layer: one function per user action. Every function takes an open connection of the right role
and talks to the database only through stored procedures and views (see db.py)."""
import uuid
from datetime import datetime, timedelta

import db

DELIVERY_FEE_FOOD = 19.90
DELIVERY_FEE_MARKET = 14.90
FREE_DELIVERY_FROM = 200.0


def _rows(sets, index=0):
    return sets[index] if sets and len(sets) > index else []


# ------------------------------------------------------------------ login
def authenticate_customer(email, password):
    """The admin service account looks up the stored hash; the password is verified in the application."""
    admin = db.connect(db.ADMIN_USER, db.ADMIN_PASSWORD)
    try:
        sets, _ = db.call(admin, "sp_admin_customer_auth", (email.strip().lower(),))
    finally:
        admin.close()
    rows = _rows(sets)
    if not rows or not int(rows[0]["is_active"]) or not db.verify_password(password, rows[0]["password_hash"]):
        raise db.DbError("E-posta veya parola hatalı.")
    return int(rows[0]["customer_id"])


def open_customer_connection(customer_id):
    try:
        return db.connect(db.customer_login_name(customer_id), db.DEMO_PASSWORD)
    except db.DbError:
        raise db.DbError(f"{customer_id} numaralı müşteri için veritabanı hesabı yok. "
                         "Demo için 1-20 arası müşterilerle giriş yapın (14_demo_accounts.sql).")


def open_courier_connection(courier_id):
    return db.connect(db.courier_login_name(courier_id), db.DEMO_PASSWORD)


def open_admin_connection():
    return db.connect(db.ADMIN_USER, db.ADMIN_PASSWORD)


def demo_customer_emails(limit=5):
    admin = open_admin_connection()
    try:
        sets, _ = db.call(admin, "sp_admin_customer_list")
    finally:
        admin.close()
    return [r["email"] for r in sorted(_rows(sets), key=lambda r: int(r["customer_id"]))[:limit]]


# ------------------------------------------------------------------ customer: profile and addresses
def profile(conn):
    rows = _rows(db.call(conn, "sp_customer_profile")[0])
    return rows[0] if rows else {}


def addresses(conn):
    return [a for a in _rows(db.call(conn, "sp_customer_list_addresses")[0]) if int(a["is_active"])]


def add_address(conn, title, city, district, detail):
    sets, out = db.call(conn, "sp_customer_save_address", (None, title, city, district, detail, None, None), outs=1)
    return out[0]


# ------------------------------------------------------------------ customer: catalog
def warehouses(conn):
    return db.query(conn, "SELECT DISTINCT warehouse_id, warehouse_name, city, district "
                          "FROM vw_available_market_products ORDER BY warehouse_name")


def restaurants(conn):
    return db.query(conn, "SELECT DISTINCT restaurant_id, restaurant_name, city, district, minimum_order_amount "
                          "FROM vw_available_food_items ORDER BY restaurant_name")


def market_products(conn, warehouse_id, search="", limit=60):
    return db.query(conn,
                    "SELECT market_product_id, product_name, category_name, unit, unit_price, available_quantity "
                    "FROM vw_available_market_products WHERE warehouse_id = {} AND product_name LIKE {} "
                    "ORDER BY product_name LIMIT " + str(int(limit)),
                    (warehouse_id, f"%{search}%"))


def food_items(conn, restaurant_id, search="", limit=60):
    return db.query(conn,
                    "SELECT food_item_id, food_name, category_name, price, preparation_time "
                    "FROM vw_available_food_items WHERE restaurant_id = {} AND food_name LIKE {} "
                    "ORDER BY food_name LIMIT " + str(int(limit)),
                    (restaurant_id, f"%{search}%"))


# ------------------------------------------------------------------ customer: cart
def select_cart(conn, cart_type, source_id):
    """cart_type: MARKET (source = warehouse) or YEMEK (source = restaurant). Returns cart_id."""
    _, out = db.call(conn, "sp_customer_set_cart_source", (cart_type, source_id), outs=1)
    return int(out[0])


def switch_cart_source(conn, cart_type, source_id, clear_if_needed=False):
    """Select the warehouse/restaurant of a cart. The database refuses to change the source of a non-empty cart
    (rule K6); with clear_if_needed=True the old items are removed first, then the new source is set."""
    try:
        return select_cart(conn, cart_type, source_id)
    except db.DbError as e:
        if not clear_if_needed or "Clear the cart" not in str(e):
            raise
    for item in cart_items(conn):
        if item["cart_type"] == cart_type:
            remove_cart_item(conn, item["cart_id"], item["cart_item_id"])
    return select_cart(conn, cart_type, source_id)


def add_to_cart(conn, cart_id, quantity, market_product_id=None, food_item_id=None):
    db.call(conn, "sp_customer_add_cart_item", (cart_id, market_product_id, food_item_id, quantity))


def cart_items(conn):
    return _rows(db.call(conn, "sp_customer_list_cart_items")[0])


def cart_totals(conn):
    return _rows(db.call(conn, "sp_customer_list_cart_totals")[0])


def set_cart_item_quantity(conn, cart_id, cart_item_id, quantity):
    db.call(conn, "sp_customer_set_cart_item_quantity", (cart_id, cart_item_id, quantity))


def remove_cart_item(conn, cart_id, cart_item_id):
    db.call(conn, "sp_customer_remove_cart_item", (cart_id, cart_item_id))


def delivery_fee_for(cart_type, subtotal):
    if cart_type == "MARKET":
        return 0.0 if float(subtotal) >= FREE_DELIVERY_FROM else DELIVERY_FEE_MARKET
    return DELIVERY_FEE_FOOD


# ------------------------------------------------------------------ customer: orders and payment (transactions live in the DB)
def create_order(conn, cart_id, address_id, delivery_fee, campaign_code=None):
    """One database transaction: stock reservation, price/address snapshot, campaign, cart clean-up."""
    _, out = db.call(conn, "sp_customer_create_order",
                     (cart_id, address_id, f"{delivery_fee:.2f}", campaign_code or None), outs=1)
    return int(out[0])


def pay(conn, order_id, success=True):
    """success=False simulates a declined card (a FAILED attempt is stored, the order stays payable)."""
    ref = "APP-" + uuid.uuid4().hex[:12].upper()
    _, out = db.call(conn, "sp_customer_process_payment", (order_id, 1 if success else 0, ref), outs=2)
    return {"payment_id": out[0], "amount": out[1], "reference": ref}


def cancel_order(conn, order_id):
    db.call(conn, "sp_customer_cancel_order", (order_id,))


def orders(conn):
    return _rows(db.call(conn, "sp_customer_list_orders")[0])


def order_items(conn, order_id):
    return [i for i in _rows(db.call(conn, "sp_customer_list_order_items")[0]) if int(i["order_id"]) == int(order_id)]


def order_history(conn, order_id):
    return _rows(db.call(conn, "sp_customer_order_history", (order_id,))[0])


def payments(conn, order_id):
    return [p for p in _rows(db.call(conn, "sp_customer_list_payments")[0]) if int(p["order_id"]) == int(order_id)]


def submit_review(conn, order_id, rating, comment):
    _, out = db.call(conn, "sp_customer_submit_review", (order_id, rating, comment or None), outs=1)
    return out[0]


def reviews(conn):
    return _rows(db.call(conn, "sp_customer_list_reviews")[0])


# ------------------------------------------------------------------ courier
def courier_deliveries(conn):
    return _rows(db.call(conn, "sp_courier_list_deliveries")[0])


def courier_update(conn, order_id, new_status):
    db.call(conn, "sp_courier_update_delivery_status", (order_id, new_status))


def courier_availability(conn):
    rows = _rows(db.call(conn, "sp_courier_get_availability")[0])
    return rows[0] if rows else {}


def courier_set_available(conn, available):
    db.call(conn, "sp_courier_set_availability", (1 if available else 0,))


# ------------------------------------------------------------------ admin
def dashboard(conn):
    rows = db.query(conn, "SELECT * FROM vw_admin_dashboard")
    return rows[0] if rows else {}


def orders_in_progress(conn, limit=50):
    return db.query(conn,
                    "SELECT order_id, order_type, source_name, order_status, total_amount, created_at "
                    "FROM vw_order_summary WHERE order_status IN ('CONFIRMED','PREPARING','READY','ON_THE_WAY') "
                    "ORDER BY created_at DESC LIMIT " + str(int(limit)))


def assignable_couriers(conn, restaurant_id=None, limit=30):
    sql = ("SELECT courier_id, first_name, last_name, vehicle_type, restaurant_name "
           "FROM vw_courier_availability WHERE can_be_assigned = 1 AND ")
    if restaurant_id is None:
        return db.query(conn, sql + "restaurant_id IS NULL ORDER BY courier_id LIMIT " + str(int(limit)))
    return db.query(conn, sql + "restaurant_id = {} ORDER BY courier_id LIMIT " + str(int(limit)), (restaurant_id,))


def order_source(conn, order_id):
    rows = db.query(conn, "SELECT restaurant_id, order_status FROM vw_order_summary WHERE order_id = {}", (order_id,))
    return rows[0] if rows else {}


def admin_advance(conn, order_id, new_status):
    db.call(conn, "sp_advance_order_preparation", (order_id, new_status))


def admin_assign_courier(conn, order_id, courier_id, eta_minutes=30):
    eta = (datetime.now() + timedelta(minutes=eta_minutes)).strftime("%Y-%m-%d %H:%M:%S")
    db.call(conn, "sp_assign_courier", (order_id, courier_id, eta))


def admin_set_inventory(conn, warehouse_id, product_id, quantity):
    db.call(conn, "sp_set_inventory_quantity", (warehouse_id, product_id, quantity))


def report(conn, name):
    allowed = {"daily": "SELECT * FROM vw_daily_order_statistics ORDER BY order_date DESC LIMIT 60",
               "products": "SELECT * FROM vw_product_sales ORDER BY gross_item_sales DESC LIMIT 50",
               "restaurants": "SELECT * FROM vw_restaurant_performance ORDER BY delivered_sales_amount DESC LIMIT 50",
               "couriers": "SELECT * FROM vw_courier_performance ORDER BY delivered_count DESC LIMIT 50",
               "campaigns": "SELECT * FROM vw_campaign_usage ORDER BY campaign_id"}
    return db.query(conn, allowed[name])
