# BIL372 Sipariş Sistemi – Uygulama (Streamlit)

Katmanlar: `app.py` (arayüz) → `services.py` (iş mantığı) → `db.py` (ODBC/MySQL) → saklı yordamlar + view'lar.

## Veritabanı hazırlığı (sırayla)
01_database_setup → generator → 13_load_data → 03 → 12 → 02, 04, 05, 06 → **14_demo_accounts.sql**

## Kurulum
    pip3 install -r requirements.txt
ODBC için (Mac): `brew install unixodbc` + MySQL Connector/ODBC (dev.mysql.com).
ODBC kurmak istemezsen: `export DB_DRIVER=connector` (mysql-connector-python kullanır).

## Çalıştırma
    export DB_HOST=127.0.0.1 DB_PORT=3306   # gerekirse
    streamlit run app.py

## Demo girişleri
- Müşteri: ekranda listelenen e-postalar (müşteri 1-20), parola `Demo123!`
- Kurye: 1-10 arası numara seç
- Yönetici: parola `admin123` (env `APP_ADMIN_PASSWORD` ile değişir)

Not: Müşteri/kurye işlemleri kendi MySQL hesaplarıyla (getir_c_<id>, getir_k_<id>) yapılır; roller yalnızca
procedure EXECUTE + view SELECT yetkisine sahiptir. Demo parolaları sadece demo içindir.
