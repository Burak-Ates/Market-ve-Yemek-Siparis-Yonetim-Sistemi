"""BIL372 Market + Yemek siparis sistemi - Streamlit arayuzu (sunum katmani).

Katmanlar:  app.py (arayuz)  ->  services.py (is mantigi)  ->  db.py (ODBC)  ->  MySQL (procedure / view)
Calistirma:  streamlit run app.py
"""
import os

import pandas as pd
import streamlit as st

import db
import services as s

st.set_page_config(page_title="BIL372 Sipariş Sistemi", page_icon="🛵", layout="wide")
ADMIN_UI_PASSWORD = os.getenv("APP_ADMIN_PASSWORD", "admin123")   # demo only
STATUS_TR = {"CREATED": "Ödeme bekliyor", "CONFIRMED": "Onaylandı", "PREPARING": "Hazırlanıyor", "READY": "Hazır",
             "ON_THE_WAY": "Yolda", "DELIVERED": "Teslim edildi", "CANCELLED": "İptal", "DELIVERY_FAILED": "Teslim edilemedi"}


# ------------------------------------------------------------------ helpers
def act(fn, *args, ok=None, **kwargs):
    """Run a service call; show the database/business-rule message instead of a stack trace."""
    try:
        result = fn(*args, **kwargs)
        if ok:
            st.success(ok)
        return True, result
    except db.DbError as e:
        st.error(str(e))
        return False, None


def table(rows, columns=None, **kw):
    if not rows:
        st.info("Kayıt yok.")
        return
    df = pd.DataFrame(rows)
    if columns:
        df = df[[c for c in columns if c in df.columns]]
    st.dataframe(df, hide_index=True, width="stretch", **kw)


def money(x):
    return f"{float(x):,.2f} TL"


@st.cache_data(ttl=600, show_spinner=False)
def cached_warehouses(_conn, who):
    return s.warehouses(_conn)


@st.cache_data(ttl=600, show_spinner=False)
def cached_restaurants(_conn, who):
    return s.restaurants(_conn)


@st.cache_data(ttl=300, show_spinner="Rapor hazırlanıyor (büyük tablolar taranıyor)...")
def cached_report(_conn, name):
    return s.report(_conn, name)


def logout():
    conn = st.session_state.get("conn")
    if conn is not None:
        try:
            conn.close()
        except Exception:
            pass
    for key in ("role", "conn", "user_id", "user_label"):
        st.session_state.pop(key, None)
    st.rerun()


# ------------------------------------------------------------------ login
def login_page():
    st.title("🛵 BIL372 Sipariş Sistemi")
    st.caption("Market + Yemek siparişi · Rol bazlı veritabanı hesapları · Tüm işlemler saklı yordamlar (procedure) ile")
    tab_c, tab_k, tab_a = st.tabs(["Müşteri", "Kurye", "Yönetici"])

    with tab_c:
        with st.form("login_customer"):
            email = st.text_input("E-posta", key="login_email")
            password = st.text_input("Parola", type="password", key="login_password")
            if st.form_submit_button("Giriş yap"):
                ok, cid = act(s.authenticate_customer, email, password)
                if ok:
                    ok, conn = act(s.open_customer_connection, cid)
                    if ok:
                        st.session_state.update(role="customer", conn=conn, user_id=cid, user_label=email)
                        st.rerun()
        try:
            emails = s.demo_customer_emails(5)
            st.caption("Demo müşteriler (parola: Demo123!): " + ", ".join(emails))
        except db.DbError:
            pass

    with tab_k:
        with st.form("login_courier"):
            kid = st.selectbox("Kurye numarası (demo: 1-10)", list(range(1, 11)), key="login_courier_id")
            if st.form_submit_button("Kurye olarak gir"):
                ok, conn = act(s.open_courier_connection, kid)
                if ok:
                    st.session_state.update(role="courier", conn=conn, user_id=kid, user_label=f"Kurye #{kid}")
                    st.rerun()

    with tab_a:
        with st.form("login_admin"):
            pw = st.text_input("Yönetici parolası", type="password", key="login_admin_pw")
            if st.form_submit_button("Yönetici girişi"):
                if pw != ADMIN_UI_PASSWORD:
                    st.error("Parola hatalı.")
                else:
                    ok, conn = act(s.open_admin_connection)
                    if ok:
                        st.session_state.update(role="admin", conn=conn, user_id=0, user_label="Yönetici")
                        st.rerun()
        st.caption("Demo parolası README.md içinde.")


# ------------------------------------------------------------------ customer
def customer_shop(conn, uid):
    st.header("Alışveriş")
    kind = st.radio("Sipariş türü", ["Market", "Yemek"], horizontal=True, key="shop_kind")
    clear = st.checkbox("Sepette başka bir depo/restoranın ürünleri varsa sepeti boşalt", key="shop_clear")
    search = st.text_input("Ürün ara", key="shop_search")

    if kind == "Market":
        whs = cached_warehouses(conn, uid)
        wh = st.selectbox("Depo", whs, format_func=lambda w: f"{w['warehouse_name']} ({w['city']})", key="shop_wh")
        products = s.market_products(conn, wh["warehouse_id"], search)
        table(products, ["product_name", "category_name", "unit", "unit_price", "available_quantity"])
        if products:
            p = st.selectbox("Ürün seç", products, key="shop_product",
                             format_func=lambda x: f"{x['product_name']} · {money(x['unit_price'])} (stok {x['available_quantity']})")
            qty = st.number_input("Adet", 1, 20, 1, key="shop_qty")
            if st.button("Sepete ekle", key="shop_add"):
                ok, cart = act(s.switch_cart_source, conn, "MARKET", wh["warehouse_id"], clear_if_needed=clear)
                if ok:
                    act(s.add_to_cart, conn, cart, int(qty), market_product_id=int(p["market_product_id"]),
                        ok=f"{p['product_name']} sepete eklendi.")
    else:
        rests = cached_restaurants(conn, uid)
        r = st.selectbox("Restoran", rests, key="shop_rest",
                         format_func=lambda x: f"{x['restaurant_name']} · min {money(x['minimum_order_amount'])}")
        foods = s.food_items(conn, r["restaurant_id"], search)
        table(foods, ["food_name", "category_name", "price", "preparation_time"])
        if foods:
            f = st.selectbox("Yemek seç", foods, key="shop_food",
                             format_func=lambda x: f"{x['food_name']} · {money(x['price'])}")
            qty = st.number_input("Adet", 1, 10, 1, key="shop_qty_food")
            if st.button("Sepete ekle", key="shop_add_food"):
                ok, cart = act(s.switch_cart_source, conn, "YEMEK", r["restaurant_id"], clear_if_needed=clear)
                if ok:
                    act(s.add_to_cart, conn, cart, int(qty), food_item_id=int(f["food_item_id"]),
                        ok=f"{f['food_name']} sepete eklendi.")


def customer_cart(conn, uid):
    st.header("Sepetim")
    totals = [t for t in s.cart_totals(conn) if int(t["item_count"]) > 0]
    if not totals:
        st.info("Sepetiniz boş. Alışveriş sayfasından ürün ekleyin.")
        return
    cart = st.selectbox("Sepet", totals, key="cart_pick",
                        format_func=lambda t: f"{t['cart_type']} · {t['item_count']} kalem · {money(t['subtotal'])}")
    items = [i for i in s.cart_items(conn) if int(i["cart_id"]) == int(cart["cart_id"])]
    table(items, ["cart_item_id", "product_name", "quantity", "unit_price", "line_total", "available_quantity", "is_orderable"])

    col1, col2, col3 = st.columns([3, 1, 2])
    with col1:
        item = st.selectbox("Kalem", items, key="cart_item", format_func=lambda i: f"{i['product_name']} (x{i['quantity']})")
    with col2:
        new_qty = st.number_input("Yeni adet", 1, 50, int(item["quantity"]), key="cart_qty")
    with col3:
        st.write("")
        if st.button("Adedi güncelle", key="cart_update"):
            ok, _ = act(s.set_cart_item_quantity, conn, item["cart_id"], item["cart_item_id"], int(new_qty), ok="Güncellendi.")
            if ok:
                st.rerun()
        if st.button("Kalemi sil", key="cart_remove"):
            ok, _ = act(s.remove_cart_item, conn, item["cart_id"], item["cart_item_id"], ok="Silindi.")
            if ok:
                st.rerun()

    st.subheader("Siparişi tamamla")
    addrs = s.addresses(conn)
    addr = st.selectbox("Teslimat adresi", addrs, key="cart_addr", format_func=lambda a: f"{a['title']} · {a['full_address']}")
    code = st.text_input("Kampanya kodu (isteğe bağlı)", key="cart_code")
    fee = s.delivery_fee_for(cart["cart_type"], cart["subtotal"])
    st.write(f"Ara toplam **{money(cart['subtotal'])}** · Teslimat **{money(fee)}**")
    if st.button("Sipariş oluştur", type="primary", key="cart_order"):
        ok, oid = act(s.create_order, conn, int(cart["cart_id"]), int(addr["address_id"]), fee, code.strip() or None)
        if ok:
            st.success(f"Sipariş #{oid} oluşturuldu. Stok rezerve edildi; 10 dakika içinde "
                       "**Siparişlerim** sayfasından ödeme yapın, yoksa otomatik iptal edilir.")
            st.session_state["last_order"] = oid


def customer_orders(conn, uid):
    st.header("Siparişlerim")
    orders = sorted(s.orders(conn), key=lambda o: o["created_at"], reverse=True)
    if not orders:
        st.info("Henüz siparişiniz yok.")
        return
    view = [dict(o, order_status=STATUS_TR.get(o["order_status"], o["order_status"])) for o in orders]
    table(view, ["order_id", "order_type", "source_name", "order_status", "total_amount", "created_at", "payment_deadline"])
    default = 0
    if st.session_state.get("last_order"):
        ids = [int(o["order_id"]) for o in orders]
        if st.session_state["last_order"] in ids:
            default = ids.index(st.session_state["last_order"])
    order = st.selectbox("Sipariş seç", orders, index=default, key="orders_pick",
                         format_func=lambda o: f"#{o['order_id']} · {STATUS_TR.get(o['order_status'], o['order_status'])} · {money(o['total_amount'])}")
    oid = int(order["order_id"])
    st.subheader(f"Sipariş #{oid}")
    c1, c2 = st.columns(2)
    with c1:
        st.caption("Ürünler")
        table(s.order_items(conn, oid), ["product_name_snapshot", "quantity", "unit_price", "line_total"])
    with c2:
        st.caption("Durum geçmişi")
        table(s.order_history(conn, oid), ["old_status", "new_status", "changed_at"])

    if order["order_status"] == "CREATED":
        st.warning(f"Ödeme son tarihi: {order['payment_deadline']}")
        b1, b2 = st.columns(2)
        if b1.button("Ödemeyi yap (başarılı)", type="primary", key="pay_ok"):
            ok, res = act(s.pay, conn, oid, True)
            if ok:
                st.success(f"Ödeme alındı: {money(res['amount'])} · ref {res['reference']}")
                st.rerun()
        if b2.button("Ödemeyi reddet (simülasyon)", key="pay_fail"):
            ok, res = act(s.pay, conn, oid, False)
            if ok:
                st.warning("Ödeme başarısız oldu. Sipariş süre dolana kadar tekrar ödenebilir.")
    if int(order["is_cancellable"]):
        if st.button("Siparişi iptal et", key="order_cancel"):
            ok, _ = act(s.cancel_order, conn, oid, ok="Sipariş iptal edildi.")
            if ok:
                st.rerun()
    pays = s.payments(conn, oid)
    if pays:
        st.caption("Ödeme denemeleri")
        table(pays, ["payment_status", "transaction_reference", "created_at", "paid_at"])

    if order["order_status"] == "DELIVERED":
        reviewed = {int(r["order_id"]) for r in s.reviews(conn)}
        if oid in reviewed:
            st.info("Bu sipariş için değerlendirme yaptınız.")
        else:
            st.subheader("Siparişi değerlendir")
            rating = st.slider("Puan", 1, 5, 5, key="review_rating")
            comment = st.text_area("Yorum", key="review_comment")
            if st.button("Değerlendirmeyi gönder", key="review_send"):
                ok, _ = act(s.submit_review, conn, oid, int(rating), comment, ok="Teşekkürler!")
                if ok:
                    st.rerun()


def customer_profile(conn, uid):
    st.header("Profil ve adresler")
    p = s.profile(conn)
    st.write(f"**{p.get('first_name', '')} {p.get('last_name', '')}** · {p.get('email', '')} · {p.get('phone', '')}")
    table(s.addresses(conn), ["address_id", "title", "city", "district", "address_detail", "is_default"])
    with st.form("new_address"):
        st.subheader("Yeni adres")
        title = st.text_input("Başlık", "Ev")
        city = st.text_input("Şehir")
        district = st.text_input("İlçe")
        detail = st.text_area("Adres")
        if st.form_submit_button("Adresi kaydet"):
            ok, _ = act(s.add_address, conn, title, city, district, detail, ok="Adres eklendi.")
            if ok:
                st.rerun()


# ------------------------------------------------------------------ courier
def courier_page(conn, uid):
    st.header("Teslimatlarım")
    av = s.courier_availability(conn)
    st.write(f"**{av.get('first_name', '')} {av.get('last_name', '')}** · {av.get('vehicle_type', '')} · "
             f"{'müsait' if int(av.get('is_available', 0)) else 'müsait değil'}")
    now_available = st.toggle("Müsaitim", value=bool(int(av.get("is_available", 0))), key="courier_toggle")
    if now_available != bool(int(av.get("is_available", 0))):
        ok, _ = act(s.courier_set_available, conn, now_available, ok="Müsaitlik güncellendi.")
        if ok:
            st.rerun()
    deliveries = s.courier_deliveries(conn)
    active = [d for d in deliveries if d["delivery_status"] in ("ASSIGNED", "PICKED_UP")]
    st.subheader("Aktif teslimat")
    if not active:
        st.info("Şu an size atanmış aktif teslimat yok.")
    for d in active:
        st.write(f"Sipariş **#{d['order_id']}** · durum **{d['delivery_status']}**")
        if d["delivery_status"] == "ASSIGNED" and st.button("Siparişi aldım (PICKED_UP)", key=f"pick_{d['order_id']}"):
            ok, _ = act(s.courier_update, conn, int(d["order_id"]), "PICKED_UP", ok="Güncellendi.")
            if ok:
                st.rerun()
        if d["delivery_status"] == "PICKED_UP":
            b1, b2 = st.columns(2)
            if b1.button("Teslim ettim (DELIVERED)", key=f"done_{d['order_id']}", type="primary"):
                ok, _ = act(s.courier_update, conn, int(d["order_id"]), "DELIVERED", ok="Teslim edildi.")
                if ok:
                    st.rerun()
            if b2.button("Teslim edilemedi (FAILED)", key=f"fail_{d['order_id']}"):
                ok, _ = act(s.courier_update, conn, int(d["order_id"]), "FAILED", ok="Kaydedildi.")
                if ok:
                    st.rerun()
    st.subheader("Geçmiş teslimatlar")
    history = sorted(deliveries, key=lambda d: d["order_id"], reverse=True)[:100]
    table(history, ["order_id", "order_type", "delivery_status", "assigned_at", "delivered_at"])


# ------------------------------------------------------------------ admin
def admin_dashboard(conn):
    st.header("Gösterge paneli")
    d = s.dashboard(conn)
    cols = st.columns(4)
    items = [("Müşteri", d["customer_count"]), ("Restoran (açık)", f"{d['restaurant_count']} ({d['open_restaurant_count']})"),
             ("Sipariş", d["order_count"]), ("Teslim edilen", d["delivered_order_count"]),
             ("Ödenmemiş", d["unpaid_order_count"]), ("Aktif teslimat", d["active_delivery_count"]),
             ("Başarısız teslimat", d["failed_delivery_count"])]
    for i, (label, value) in enumerate(items):
        cols[i % 4].metric(label, f"{int(value):,}" if str(value).isdigit() else value)


def admin_orders(conn):
    st.header("Sipariş yönetimi")
    orders = s.orders_in_progress(conn)
    table(orders, ["order_id", "order_type", "source_name", "order_status", "total_amount", "created_at"])
    if not orders:
        return
    o = st.selectbox("Sipariş", orders, key="adm_order",
                     format_func=lambda x: f"#{x['order_id']} · {x['order_status']} · {x['source_name']}")
    oid, status = int(o["order_id"]), o["order_status"]
    if status == "CONFIRMED" and st.button("Hazırlanmaya başla", key="adm_prep"):
        ok, _ = act(s.admin_advance, conn, oid, "PREPARING", ok="PREPARING")
        if ok:
            st.rerun()
    if status == "PREPARING" and st.button("Hazır işaretle", key="adm_ready"):
        ok, _ = act(s.admin_advance, conn, oid, "READY", ok="READY")
        if ok:
            st.rerun()
    if status == "READY":
        src = s.order_source(conn, oid)
        rid = src.get("restaurant_id")
        couriers = s.assignable_couriers(conn, None if rid is None else int(rid))
        if not couriers:
            st.warning("Atanabilir müsait kurye yok.")
        else:
            k = st.selectbox("Kurye", couriers, key="adm_courier",
                             format_func=lambda c: f"#{c['courier_id']} {c['first_name']} {c['last_name']} ({c['vehicle_type']})")
            if st.button("Kuryeyi ata", key="adm_assign"):
                ok, _ = act(s.admin_assign_courier, conn, oid, int(k["courier_id"]), ok="Kurye atandı.")
                if ok:
                    st.rerun()
    if status == "ON_THE_WAY":
        st.info("Sipariş yolda; teslimat durumunu kurye günceller.")


def admin_reports(conn):
    st.header("Raporlar")
    names = [("daily", "Günlük sipariş"), ("products", "Ürün satışları"), ("restaurants", "Restoran performansı"),
             ("couriers", "Kurye performansı"), ("campaigns", "Kampanya kullanımı")]
    tabs = st.tabs([n[1] for n in names])
    for tab, (key, _) in zip(tabs, names):
        with tab:
            table(cached_report(conn, key))


def admin_stock(conn):
    st.header("Stok güncelle")
    with st.form("stock_form"):
        wh = st.number_input("Depo no", 1, 100000, 1, key="stock_wh")
        pid = st.number_input("Ürün no", 1, 1000000, 1, key="stock_pid")
        qty = st.number_input("Yeni miktar", 0, 100000, 100, key="stock_qty")
        if st.form_submit_button("Güncelle"):
            act(s.admin_set_inventory, conn, int(wh), int(pid), int(qty), ok="Stok güncellendi.")


# ------------------------------------------------------------------ main
def main():
    role = st.session_state.get("role")
    if not role:
        login_page()
        return
    conn, uid = st.session_state["conn"], st.session_state["user_id"]
    with st.sidebar:
        st.write(f"👤 {st.session_state['user_label']}")
        pages = {"customer": ["Alışveriş", "Sepetim", "Siparişlerim", "Profil ve adresler"],
                 "courier": ["Teslimatlarım"],
                 "admin": ["Gösterge paneli", "Sipariş yönetimi", "Raporlar", "Stok"]}[role]
        page = st.radio("Menü", pages, key="menu")
        if st.button("Çıkış", key="logout"):
            logout()
    try:
        if role == "customer":
            {"Alışveriş": customer_shop, "Sepetim": customer_cart, "Siparişlerim": customer_orders,
             "Profil ve adresler": customer_profile}[page](conn, uid)
        elif role == "courier":
            courier_page(conn, uid)
        else:
            {"Gösterge paneli": admin_dashboard, "Sipariş yönetimi": admin_orders, "Raporlar": admin_reports,
             "Stok": admin_stock}[page](conn)
    except db.DbError as e:
        st.error(f"Veritabanı hatası: {e}. Bağlantı kopmuş olabilir; çıkış yapıp yeniden giriş yapın.")


main()
