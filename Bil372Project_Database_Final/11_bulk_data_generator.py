#!/usr/bin/env python3
"""
BIL372 | Synthetic data generator for the Market + Yemek order database.

Writes one CSV file per table (no third-party packages needed). The files are
loaded with 13_load_data.sql (LOAD DATA LOCAL INFILE = bulk load).

RUN ORDER (important):
    1. 01_database_setup.sql      tables only (no triggers yet)
    2. python3 11_bulk_data_generator.py --out data
    3. 13_load_data.sql           bulk load the CSV files
    4. 03_reporting_views.sql     (the audit uses vw_order_totals)
    5. 12_integrity_audit.sql     every violation_count must be 0
    6. 02_business_rules.sql, 04, 05, 06, 07 ...

Why triggers come AFTER the load: 02_business_rules.sql only accepts brand-new
orders (CREATED, PENDING payments inside 10 minutes ...). Historical data has
finished orders, so it can only be inserted while those triggers do not exist.

The data respects every rule checked by 12_integrity_audit.sql:
  * no CREATED orders (open orders would expire after 10 minutes) -> no reserved stock
  * every order has items, a history chain CREATED -> ... -> final status
  * every non-cancelled order has exactly one SUCCESS/REFUNDED payment paid < 10 min
  * delivery status always matches order status, one active delivery per courier
  * reviews only on DELIVERED orders, at most one campaign per order
"""
import argparse
import csv
import hashlib
import os
import random
import secrets
from datetime import datetime, timedelta

FMT = "%Y-%m-%d %H:%M:%S"
NULL = r"\N"          # LOAD DATA reads an unquoted \N as NULL

TR_FOLD = str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU")


def fold(s):
    return s.translate(TR_FOLD)


def sec(a, b):
    return timedelta(seconds=random.randint(a, b))


def mins(a, b):
    return timedelta(minutes=random.randint(a, b))


class Out:
    """CSV writer for one table."""

    def __init__(self, folder, name):
        self.path = os.path.join(folder, name + ".csv")
        self.f = open(self.path, "w", newline="", encoding="utf-8")
        self.w = csv.writer(self.f, lineterminator="\n")
        self.n = 0

    def row(self, *vals):
        out = []
        for v in vals:
            if v is None:
                out.append(NULL)
            elif isinstance(v, bool):
                out.append(int(v))
            elif isinstance(v, datetime):
                out.append(v.strftime(FMT))
            else:
                out.append(v)
        self.w.writerow(out)
        self.n += 1

    def close(self):
        self.f.close()


def money(x):
    return f"{x:.2f}"


# --------------------------------------------------------------------------
# Static pools
# --------------------------------------------------------------------------
FIRST = ["Ahmet", "Mehmet", "Mustafa", "Ali", "Hüseyin", "Hasan", "İbrahim", "Yusuf", "Emre", "Burak",
         "Can", "Cem", "Deniz", "Eren", "Furkan", "Gökhan", "Kerem", "Murat", "Onur", "Serkan",
         "Ayşe", "Fatma", "Emine", "Hatice", "Zeynep", "Elif", "Merve", "Büşra", "Selin", "Esra",
         "Derya", "Gamze", "Gizem", "Ece", "Ebru", "Pınar", "Seda", "Tuğba", "Yasemin", "Zehra",
         "Arjen", "Cansu", "Damla", "Irmak", "Naz", "Sevgi", "Tolga", "Umut", "Volkan", "Yağmur"]
LAST = ["Yılmaz", "Kaya", "Demir", "Şahin", "Çelik", "Yıldız", "Yıldırım", "Öztürk", "Aydın", "Özdemir",
        "Arslan", "Doğan", "Kılıç", "Aslan", "Çetin", "Kara", "Koç", "Kurt", "Özkan", "Şimşek",
        "Polat", "Korkmaz", "Özcan", "Çakır", "Erdoğan", "Yavuz", "Can", "Acar", "Şen", "Aksoy",
        "Aktaş", "Ateş", "Tüysüz", "Güneş", "Bulut", "Tekin", "Karakaya", "Bozkurt", "Avcı", "Ünal",
        "Taş", "Işık", "Kaplan", "Turan", "Erdem", "Güler", "Duman", "Sönmez", "Bayrak", "Uçar"]

CITIES = {
    "Ankara": (39.93, 32.86, ["Çankaya", "Keçiören", "Yenimahalle", "Mamak", "Etimesgut", "Sincan"]),
    "İstanbul": (41.01, 28.97, ["Kadıköy", "Beşiktaş", "Üsküdar", "Şişli", "Bakırköy", "Maltepe"]),
    "İzmir": (38.42, 27.14, ["Konak", "Bornova", "Karşıyaka", "Buca", "Bayraklı", "Çiğli"]),
    "Bursa": (40.19, 29.06, ["Osmangazi", "Nilüfer", "Yıldırım", "Mudanya", "Gemlik", "İnegöl"]),
    "Antalya": (36.90, 30.69, ["Muratpaşa", "Konyaaltı", "Kepez", "Alanya", "Manavgat", "Lara"]),
    "Adana": (37.00, 35.32, ["Seyhan", "Çukurova", "Yüreğir", "Sarıçam", "Ceyhan", "Kozan"]),
    "Konya": (37.87, 32.48, ["Selçuklu", "Meram", "Karatay", "Ereğli", "Akşehir", "Beyşehir"]),
    "Gaziantep": (37.07, 37.38, ["Şahinbey", "Şehitkamil", "Oğuzeli", "Nizip", "Islahiye", "Araban"]),
}
CITY_NAMES = list(CITIES)
STREETS = ["Atatürk", "Cumhuriyet", "İnönü", "Gazi", "Barış", "Fatih", "Yıldız", "Çiçek", "Lale", "Gül",
           "Menekşe", "Papatya", "Kavak", "Çınar", "Meşe", "Zafer", "Hürriyet", "Bahçe", "Deniz", "Güneş"]

MARKET_CATS = [
    ("Meyve ve Sebze", ["Domates", "Salatalık", "Elma", "Muz", "Portakal", "Patates"]),
    ("Süt ve Kahvaltılık", ["Süt", "Yoğurt", "Beyaz Peynir", "Tereyağı", "Yumurta", "Zeytin"]),
    ("Et ve Tavuk", ["Dana Kıyma", "Tavuk Göğüs", "Kuzu Pirzola", "Sucuk", "Tavuk Kanat", "Hindi Füme"]),
    ("Fırın", ["Ekmek", "Simit", "Poğaça", "Lavaş", "Kruvasan", "Pide"]),
    ("Temel Gıda", ["Pirinç", "Makarna", "Un", "Şeker", "Ayçiçek Yağı", "Mercimek"]),
    ("Atıştırmalık", ["Çikolata", "Cips", "Bisküvi", "Kuruyemiş", "Gofret", "Kraker"]),
    ("Su ve İçecek", ["Su", "Maden Suyu", "Kola", "Ayran", "Meyve Suyu", "Gazoz"]),
    ("Çay ve Kahve", ["Siyah Çay", "Türk Kahvesi", "Filtre Kahve", "Bitki Çayı", "Neskafe", "Kakao"]),
    ("Dondurulmuş", ["Dondurma", "Pizza", "Patates Kızartması", "Mantı", "Börek", "Sebze Karışımı"]),
    ("Hazır Yemek", ["Konserve Fasulye", "Çorba", "Nohut Yemeği", "Salça", "Turşu", "Hazır Pilav"]),
    ("Temizlik", ["Bulaşık Deterjanı", "Çamaşır Suyu", "Yüzey Temizleyici", "Çamaşır Deterjanı", "Sünger", "Cam Temizleyici"]),
    ("Kişisel Bakım", ["Şampuan", "Diş Macunu", "Sabun", "Deodorant", "Duş Jeli", "El Kremi"]),
    ("Kağıt Ürünleri", ["Tuvalet Kağıdı", "Kağıt Havlu", "Peçete", "Islak Mendil", "Çöp Poşeti", "Alüminyum Folyo"]),
    ("Bebek", ["Bebek Bezi", "Bebek Maması", "Bebek Şampuanı", "Biberon", "Bebek Bisküvisi", "Islak Havlu"]),
    ("Evcil Hayvan", ["Kedi Maması", "Köpek Maması", "Kedi Kumu", "Kuş Yemi", "Balık Yemi", "Ödül Maması"]),
    ("Kozmetik", ["Nemlendirici", "Güneş Kremi", "Ruj", "Maskara", "Parfüm", "Makyaj Temizleyici"]),
    ("Ev ve Yaşam", ["Pil", "Ampul", "Mum", "Çakmak", "Çorap", "Havlu"]),
    ("Kırtasiye", ["Defter", "Kalem", "Silgi", "Zımba", "Boya Kalemi", "Yapıştırıcı"]),
    ("Organik", ["Organik Bal", "Organik Yumurta", "Organik Zeytinyağı", "Organik Pekmez", "Organik Un", "Organik Süt"]),
    ("Aktüel", ["Termos", "Matara", "Piknik Seti", "Şemsiye", "Powerbank", "Kulaklık"]),
]
BRANDS = ["Anadolu", "Bereket", "Lezzet", "Doğal", "Sofra", "Taze", "Yöresel", "Altın", "Gün", "Hasat"]
SIZES = ["250 g", "500 g", "1 kg", "2 kg", "1 L", "500 ml", "6'lı", "12'li", "Tekli", "Aile Boy"]
UNITS = ["adet", "kg", "paket", "litre", "kutu", "şişe"]

FOOD_CATS = [
    ("Kebap", ["Adana Kebap", "Urfa Kebap", "Tavuk Şiş", "Kuzu Şiş", "İskender", "Beyti"]),
    ("Pizza", ["Margherita", "Karışık Pizza", "Sucuklu Pizza", "Mantarlı Pizza", "Dört Peynirli", "Ton Balıklı"]),
    ("Hamburger", ["Cheeseburger", "Double Burger", "Tavuk Burger", "Mushroom Burger", "BBQ Burger", "Veggie Burger"]),
    ("Döner", ["Et Döner", "Tavuk Döner", "İskender Döner", "Dürüm Döner", "Pilav Üstü Döner", "Porsiyon Döner"]),
    ("Pide ve Lahmacun", ["Kıymalı Pide", "Kaşarlı Pide", "Lahmacun", "Kuşbaşılı Pide", "Karışık Pide", "Sucuklu Pide"]),
    ("Ev Yemekleri", ["Kuru Fasulye", "Karnıyarık", "Mercimek Çorbası", "Etli Nohut", "Taze Fasulye", "Mantı"]),
    ("Çorba", ["Ezogelin", "Domates Çorbası", "Tarhana", "Yayla Çorbası", "İşkembe", "Düğün Çorbası"]),
    ("Tavuk", ["Çıtır Tavuk", "Tavuk Wrap", "Izgara Tavuk", "Tavuk Kanat", "Tavuk Nugget", "Köri Tavuk"]),
    ("Balık", ["Levrek Izgara", "Çipura", "Hamsi Tava", "Balık Ekmek", "Kalamar", "Karides Güveç"]),
    ("Makarna", ["Penne Arrabbiata", "Spagetti Bolonez", "Fettuccine Alfredo", "Fırın Makarna", "Pesto Makarna", "Lazanya"]),
    ("Salata", ["Çoban Salata", "Sezar Salata", "Akdeniz Salata", "Ton Balıklı Salata", "Tavuklu Salata", "Gavurdağı"]),
    ("Tatlı", ["Baklava", "Künefe", "Sütlaç", "Tiramisu", "Cheesecake", "Profiterol"]),
    ("İçecek", ["Kola", "Ayran", "Limonata", "Soğuk Çay", "Su", "Meyve Suyu"]),
    ("Kahvaltı", ["Serpme Kahvaltı", "Menemen", "Sucuklu Yumurta", "Kahvaltı Tabağı", "Omlet", "Gözleme"]),
    ("Sandviç ve Tost", ["Karışık Tost", "Kaşarlı Tost", "Club Sandviç", "Tavuklu Sandviç", "Ayvalık Tostu", "Bazlama Tost"]),
    ("Dünya Mutfağı", ["Sushi Set", "Pad Thai", "Burrito", "Falafel Tabağı", "Noodle", "Tacos"]),
    ("Vegan", ["Vegan Burger", "Falafel Wrap", "Humus Tabağı", "Sebzeli Bowl", "Mercimek Köftesi", "Kinoa Salata"]),
    ("Çiğ Köfte", ["Çiğ Köfte Dürüm", "Çiğ Köfte Porsiyon", "Çiğ Köfte Menü", "Acılı Çiğ Köfte", "Sade Çiğ Köfte", "Kilo Çiğ Köfte"]),
    ("Pastane", ["Poğaça", "Börek", "Açma", "Simit", "Kurabiye", "Pasta Dilimi"]),
    ("Kahve", ["Latte", "Americano", "Filtre Kahve", "Türk Kahvesi", "Cappuccino", "Mocha"]),
]
VARIANTS = ["Klasik", "Acılı", "Büyük Boy", "Menü", "Özel", "Küçük Boy", "Aile Boy", "Light"]

REST_PREFIX = ["Lezzet", "Sofra", "Usta", "Anadolu", "Köşe", "Altın", "Gül", "Saray", "Meşhur", "Şef",
               "Bahçe", "Tadım", "Yeni", "Eski", "Mutlu"]
REST_SUFFIX = ["Kebap", "Pide", "Burger", "Pizza", "Döner", "Lokanta", "Mutfak", "Evi", "Durağı", "Restoran"]

COMMENTS = ["Hızlı teslimat, teşekkürler.", "Yemek sıcak geldi, çok lezzetliydi.", "Ürünler taze ve eksiksizdi.",
            "Paketleme çok iyiydi.", "Biraz geç geldi ama lezzetliydi.", "Kurye çok kibardı.",
            "Fiyat performans açısından iyi.", "Sipariş eksik geldi.", "Beklediğimden iyiydi.",
            "Tekrar sipariş veririm.", "Ürün kalitesi ortalama.", "Çok memnun kaldım."]

HOUR_WEIGHTS = [1, 1, 1, 1, 1, 1, 2, 3, 4, 5, 6, 8, 10, 9, 6, 5, 5, 6, 9, 11, 10, 7, 4, 2]


def build_hash(password, iterations=200_000):
    salt = secrets.token_hex(8)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), iterations).hex()
    return f"pbkdf2_sha256${iterations}${salt}${digest}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="data", help="output folder for CSV files")
    ap.add_argument("--scale", type=float, default=1.0, help="1.0 = 300k orders (full), 0.02 = quick test")
    ap.add_argument("--seed", type=int, default=372)
    ap.add_argument("--password", default="Demo123!", help="shared demo password of synthetic customers")
    args = ap.parse_args()

    random.seed(args.seed)
    os.makedirs(args.out, exist_ok=True)
    sc = args.scale

    def cnt(n, minimum=1):
        return max(minimum, int(round(n * sc)))

    n_cust = cnt(30000, 20)
    n_wh = cnt(20, 2)
    n_mcat = 20
    n_prod = cnt(5000, 40)
    n_rest = cnt(500, 5)
    n_fcat = 20
    food_per_rest = 40
    n_food = n_rest * food_per_rest
    n_cour = cnt(2000, 20)
    n_orders = cnt(300000, 200)
    n_carts = cnt(1000, 10)

    window_start = datetime(2025, 12, 1)
    window_end = datetime(2026, 11, 28)
    cust_start = datetime(2024, 6, 1)

    T = {name: Out(args.out, name) for name in [
        "Customer", "Address", "Warehouse", "MarketCategory", "MarketProduct", "Inventory",
        "Restaurant", "FoodCategory", "FoodItem", "Courier", "Campaign", "Cart", "CartItem",
        "Orders", "OrderItem", "Payment", "OrderStatusHistory", "Delivery", "OrderCampaign", "Review"]}

    # ---------------- Customer + Address ----------------
    shared_hash = build_hash(args.password)   # one hash for all synthetic customers (see README)
    addr_info = {}                            # address_id -> snapshot text
    for i in range(1, n_cust + 1):
        fn, ln = random.choice(FIRST), random.choice(LAST)
        created = cust_start + timedelta(seconds=random.randint(0, int((window_start - cust_start).total_seconds()) - 1))
        T["Customer"].row(i, fn, ln, f"{fold(fn).lower()}.{fold(ln).lower()}{i}@example.com",
                          f"0{5300000000 + i}", shared_hash, created, True)
        city = random.choice(CITY_NAMES)
        lat, lon, districts = CITIES[city]
        district = random.choice(districts)
        detail = f"{random.choice(STREETS)} Sk. No:{random.randint(1, 120)} D:{random.randint(1, 20)}"
        T["Address"].row(i, i, random.choice(["Ev", "İş", "Diğer"]), city, district, detail,
                         f"{lat + random.uniform(-0.08, 0.08):.7f}", f"{lon + random.uniform(-0.08, 0.08):.7f}",
                         True, True)
        addr_info[i] = f"{detail}, {district}, {city}"

    # ---------------- Warehouse ----------------
    for i in range(1, n_wh + 1):
        city = CITY_NAMES[(i - 1) % len(CITY_NAMES)]
        lat, lon, districts = CITIES[city]
        district = districts[(i - 1) % len(districts)]
        T["Warehouse"].row(i, f"Depo {city} {district} {i}", city, district,
                           f"{random.choice(STREETS)} Cd. No:{random.randint(1, 200)}",
                           f"{lat + random.uniform(-0.05, 0.05):.7f}", f"{lon + random.uniform(-0.05, 0.05):.7f}",
                           True, datetime(2024, 1, 1))

    # ---------------- MarketCategory / MarketProduct / Inventory ----------------
    for i, (name, _) in enumerate(MARKET_CATS, 1):
        T["MarketCategory"].row(i, name, None, None if i <= 8 else random.randint(1, 8))
    prod_price, prod_name = {}, {}
    for p in range(1, n_prod + 1):
        cat = (p - 1) % n_mcat + 1
        words = MARKET_CATS[cat - 1][1]
        name = f"{random.choice(BRANDS)} {random.choice(words)} {random.choice(SIZES)}"
        price = round(random.uniform(5, 200) * random.choice([1, 1, 1, 2]), 2)
        prod_price[p], prod_name[p] = price, name
        T["MarketProduct"].row(p, cat, name, None, f"869{p:010d}", random.choice(UNITS), money(price),
                               random.random() < 0.97, datetime(2024, 1, 1))
    inv_id = 0
    for w in range(1, n_wh + 1):
        for p in range(1, n_prod + 1):
            inv_id += 1
            T["Inventory"].row(inv_id, w, p, random.randint(20, 500), 0, datetime(2026, 11, 28))

    # ---------------- Restaurant / FoodCategory / FoodItem ----------------
    for r in range(1, n_rest + 1):
        city = random.choice(CITY_NAMES)
        lat, lon, districts = CITIES[city]
        district = random.choice(districts)
        active = random.random() < 0.95
        T["Restaurant"].row(
            r, f"{random.choice(REST_PREFIX)} {random.choice(REST_SUFFIX)} - {district}",
            f"0{random.choice(['312', '212', '232', '224'])}{random.randint(1000000, 9999999)}",
            f"iletisim{r}@restoran.example.com", city, district,
            f"{random.choice(STREETS)} Cd. No:{random.randint(1, 200)}",
            f"{lat + random.uniform(-0.08, 0.08):.7f}", f"{lon + random.uniform(-0.08, 0.08):.7f}",
            money(random.choice([0, 50, 75, 100, 125, 150])), random.randint(10, 45),
            active, active and random.random() < 0.8, datetime(2024, 1, 1))
    for i, (name, _) in enumerate(FOOD_CATS, 1):
        T["FoodCategory"].row(i, name, None, None if i <= 8 else random.randint(1, 8))
    food_price, food_name = {}, {}
    for f in range(1, n_food + 1):
        rest = (f - 1) // food_per_rest + 1
        cat = random.randint(1, n_fcat)
        dish = random.choice(FOOD_CATS[cat - 1][1])
        name = f"{dish} ({random.choice(VARIANTS)}) #{f}"
        price = round(random.uniform(40, 350), 2)
        food_price[f], food_name[f] = price, name
        T["FoodItem"].row(f, rest, cat, name, None, money(price), random.random() < 0.95,
                          random.randint(8, 40), datetime(2024, 1, 1))

    # ---------------- Courier ----------------
    n_market_cour = int(n_cour * 0.3)
    market_pool, rest_pool, active_couriers = [], {r: [] for r in range(1, n_rest + 1)}, set()
    for c in range(1, n_cour + 1):
        rest = None if c <= n_market_cour else (c - n_market_cour - 1) % n_rest + 1
        active = random.random() < 0.97
        available = active and random.random() < 0.9
        (market_pool if rest is None else rest_pool[rest]).append(c)
        if active:
            active_couriers.add(c)
        T["Courier"].row(c, random.choice(FIRST), random.choice(LAST), f"0{5400000000 + c}",
                         random.choices(["MOTORCYCLE", "BICYCLE", "CAR"], [70, 15, 15])[0],
                         rest, active, available, datetime(2024, 3, 1))
    busy = set()

    def pick_any(rest):
        pool = market_pool if rest is None else rest_pool[rest]
        return random.choice(pool or list(range(1, n_cour + 1)))

    def pick_free(rest):
        pool = list(market_pool if rest is None else rest_pool[rest])
        random.shuffle(pool)
        for c in pool:
            if c in active_couriers and c not in busy:
                busy.add(c)
                return c
        return None

    # ---------------- Campaign ----------------
    campaigns = [
        # id, name, code, type, discount_type, value, min_amount, max_discount, usage_limit
        (1, "Hoşgeldin İndirimi", "WELCOME10", "ALL", "PERCENTAGE", 10, 100, 50, None),
        (2, "Market Haftası", "MARKET25", "MARKET", "FIXED", 25, 200, None, None),
        (3, "Yemek Keyfi", "YEMEK15", "YEMEK", "PERCENTAGE", 15, 120, 60, None),
        (4, "Hafta Sonu Fırsatı", "HAFTASONU15", "ALL", "FIXED", 15, 90, None, None),
        (5, "Süper Fırsat", "SUPER20", "ALL", "PERCENTAGE", 20, 250, 100, 1000000),
    ]
    for c in campaigns:
        T["Campaign"].row(c[0], c[1], c[2], c[3], c[4], money(c[5]), money(c[6]),
                          None if c[7] is None else money(c[7]), datetime(2025, 11, 1),
                          datetime(2027, 12, 31), c[8], True)

    # ---------------- Cart / CartItem (a few open carts) ----------------
    cart_item_id = 0
    for cid in range(1, n_carts + 1):
        market = cid % 2 == 1
        if market:
            T["Cart"].row(cid, cid, random.randint(1, n_wh), None, window_end, window_end)
            for p in random.sample(range(1, n_prod + 1), random.randint(1, 3)):
                cart_item_id += 1
                T["CartItem"].row(cart_item_id, cid, p, None, random.randint(1, 3), window_end)
        else:
            rest = random.randint(1, n_rest)
            T["Cart"].row(cid, cid, None, rest, window_end, window_end)
            base = (rest - 1) * food_per_rest
            for f in random.sample(range(base + 1, base + food_per_rest + 1), random.randint(1, 3)):
                cart_item_id += 1
                T["CartItem"].row(cart_item_id, cid, None, f, random.randint(1, 2), window_end)

    # ---------------- Orders and everything that hangs on them ----------------
    days = (window_end - window_start).days + 1
    times = []
    for _ in range(n_orders):
        times.append(window_start + timedelta(days=random.randrange(days),
                                              hours=random.choices(range(24), HOUR_WEIGHTS)[0],
                                              minutes=random.randrange(60), seconds=random.randrange(60)))
    times.sort()

    tail = []
    for kind, base in [("CONFIRMED", 300), ("PREPARING", 300), ("READY_WAIT", 300),
                       ("READY_ASSIGNED", 200), ("ONWAY", 200)]:
        tail += [kind] * max(1, int(base * sc))
    random.shuffle(tail)
    tail = tail[: max(0, n_orders // 4)]
    first_tail = n_orders - len(tail) + 1

    main_kinds = ["DELIVERED", "REFUND", "UNPAID", "READY_FAIL", "ONWAY_FAIL"]
    main_weights = [855, 40, 70, 12, 23]

    ids = {"item": 0, "pay": 0, "hist": 0, "deliv": 0, "oc": 0, "rev": 0}

    def hist(oid, old, new, t):
        ids["hist"] += 1
        T["OrderStatusHistory"].row(ids["hist"], oid, old, new, t, None)

    def pay(oid, status, created, paid):
        ids["pay"] += 1
        T["Payment"].row(ids["pay"], oid, status, f"TXN{ids['pay']:010d}", created, paid)

    def deliv(oid, courier, status, assigned, picked, delivered, eta):
        ids["deliv"] += 1
        T["Delivery"].row(ids["deliv"], oid, courier, status, assigned, picked, delivered, eta)

    for oid, t0 in enumerate(times, 1):
        addr = random.randint(1, n_cust)
        is_market = random.random() < 0.55
        wh = random.randint(1, n_wh) if is_market else None
        rest = None if is_market else random.randint(1, n_rest)

        # ----- items -----
        n_items = random.choices([1, 2, 3, 4, 5], [25, 30, 22, 13, 10])[0]
        subtotal = 0.0
        if is_market:
            for p in random.sample(range(1, n_prod + 1), min(n_items, n_prod)):
                q = random.choices([1, 2, 3, 4, 5], [45, 25, 15, 10, 5])[0]
                price = max(0.5, round(prod_price[p] * random.choice([1, 1, 1, 1, 0.9, 0.95, 1.05, 1.1]), 2))
                ids["item"] += 1
                T["OrderItem"].row(ids["item"], oid, p, None, prod_name[p], q, money(price))
                subtotal += q * price
        else:
            base = (rest - 1) * food_per_rest
            for f in random.sample(range(base + 1, base + food_per_rest + 1), n_items):
                q = random.choices([1, 2, 3], [60, 30, 10])[0]
                price = max(0.5, round(food_price[f] * random.choice([1, 1, 1, 1, 0.9, 0.95, 1.05, 1.1]), 2))
                ids["item"] += 1
                T["OrderItem"].row(ids["item"], oid, None, f, food_name[f], q, money(price))
                subtotal += q * price
        fee = random.choice([0, 0, 9.9, 14.9, 19.9, 24.9])

        # ----- plan -----
        kind = tail[oid - first_tail] if oid >= first_tail else random.choices(main_kinds, main_weights)[0]
        courier = None
        if kind in ("READY_ASSIGNED", "ONWAY"):
            courier = pick_free(rest)
            if courier is None:
                kind = "READY_WAIT"

        hist(oid, None, "CREATED", t0)
        last = t0
        final = "CREATED"

        if kind == "UNPAID":
            n_fail = 0 if random.random() < 0.3 else random.choice([1, 1, 2])
            for k in range(n_fail):
                pay(oid, "FAILED", t0 + sec(10 + k * 100, 90 + k * 100), None)
            last = t0 + sec(600, 660)               # expired by the 1-minute event
            hist(oid, "CREATED", "CANCELLED", last)
            final = "CANCELLED"
        else:
            if random.random() < 0.08:
                pf = t0 + sec(10, 120)
                pay(oid, "FAILED", pf, None)
                s_created = pf + sec(20, 90)
            else:
                s_created = t0 + sec(10, 90)
            paid_at = s_created + sec(3, 20)        # always < 10 minutes after the order
            pay(oid, "REFUNDED" if kind == "REFUND" else "SUCCESS", s_created, paid_at)
            tc = paid_at + sec(1, 5)
            hist(oid, "CREATED", "CONFIRMED", tc)
            last, final = tc, "CONFIRMED"

            if kind == "REFUND":
                last = tc + sec(120, 540)
                hist(oid, "CONFIRMED", "CANCELLED", last)
                final = "CANCELLED"
            elif kind != "CONFIRMED":
                tp = tc + sec(60, 300)
                hist(oid, "CONFIRMED", "PREPARING", tp)
                last, final = tp, "PREPARING"
                if kind != "PREPARING":
                    tr = tp + (mins(10, 40) if rest else mins(3, 15))
                    hist(oid, "PREPARING", "READY", tr)
                    last, final = tr, "READY"
                    if kind == "READY_WAIT":
                        deliv(oid, None, "WAITING", None, None, None, None)
                    else:
                        if courier is None:
                            courier = pick_any(rest)
                        ta = tr + sec(60, 480)
                        eta = ta + mins(20, 45)
                        last = ta
                        if kind == "READY_ASSIGNED":
                            deliv(oid, courier, "ASSIGNED", ta, None, None, eta)
                        elif kind == "READY_FAIL":
                            last = ta + sec(180, 900)
                            hist(oid, "READY", "DELIVERY_FAILED", last)
                            final = "DELIVERY_FAILED"
                            deliv(oid, courier, "FAILED", ta, None, None, eta)
                        else:
                            tpk = ta + sec(60, 360)
                            hist(oid, "READY", "ON_THE_WAY", tpk)
                            last, final = tpk, "ON_THE_WAY"
                            if kind == "ONWAY":
                                deliv(oid, courier, "PICKED_UP", ta, tpk, None, eta)
                            elif kind == "ONWAY_FAIL":
                                last = tpk + sec(600, 2400)
                                hist(oid, "ON_THE_WAY", "DELIVERY_FAILED", last)
                                final = "DELIVERY_FAILED"
                                deliv(oid, courier, "FAILED", ta, tpk, None, eta)
                            else:  # DELIVERED
                                last = tpk + sec(480, 2400)
                                hist(oid, "ON_THE_WAY", "DELIVERED", last)
                                final = "DELIVERED"
                                deliv(oid, courier, "DELIVERED", ta, tpk, last, eta)
                                if random.random() < 0.312:
                                    ids["rev"] += 1
                                    rating = random.choices([1, 2, 3, 4, 5], [4, 5, 12, 30, 49])[0]
                                    comment = random.choice(COMMENTS) if random.random() < 0.4 else None
                                    T["Review"].row(ids["rev"], oid, rating, comment, last + mins(5, 2880))

        # ----- campaign (never changes totals stored elsewhere) -----
        if random.random() < 0.20:
            kind_name = "MARKET" if is_market else "YEMEK"
            eligible = [c for c in campaigns if c[3] in ("ALL", kind_name) and subtotal >= c[6]]
            if eligible:
                c = random.choice(eligible)
                disc = subtotal * c[5] / 100 if c[4] == "PERCENTAGE" else float(c[5])
                if c[7] is not None:
                    disc = min(disc, float(c[7]))
                disc = round(min(disc, subtotal), 2)
                ids["oc"] += 1
                T["OrderCampaign"].row(ids["oc"], oid, c[0], money(disc), t0)

        T["Orders"].row(oid, addr, wh, rest, final, money(fee), addr_info[addr], t0, last)

    for t in T.values():
        t.close()

    with open(os.path.join(args.out, "_demo_credentials.txt"), "w", encoding="utf-8") as f:
        f.write(f"All synthetic customers share the demo password: {args.password}\n")
        f.write("Hash format: pbkdf2_sha256$<iterations>$<salt>$<hex digest> (hashlib.pbkdf2_hmac, sha256)\n")
        f.write("Example login: ahmet... see Customer.csv (customer_id 1, email column)\n")

    total = 0
    print(f"{'table':<20}{'rows':>12}")
    for name, t in T.items():
        print(f"{name:<20}{t.n:>12,}")
        total += t.n
    print(f"{'TOTAL':<20}{total:>12,}")
    print(f"CSV folder: {os.path.abspath(args.out)}")
    print(f"Demo password for every customer: {args.password}")


if __name__ == "__main__":
    main()
