"""Data-access layer: connects to MySQL with ODBC (pyodbc) or the native connector and calls stored procedures.

The database identifies the actor from the MySQL login name (getir_c_<id>, getir_k_<id>), so each role connects
with its own account. The application never touches tables directly: it calls stored procedures
(INSERT/UPDATE/DELETE are not granted to the roles) and reads the public views.

Configuration (environment variables, defaults suit a local demo):
    DB_DRIVER        odbc | connector      (default: odbc)
    ODBC_DRIVER      name shown by `odbcinst -q -d`, e.g. "MySQL ODBC 9.1 Unicode Driver"
    DB_HOST, DB_PORT, DB_NAME
    DEMO_ACCOUNT_PASSWORD   password of the demo accounts created by 14_demo_accounts.sql
    ADMIN_SERVICE_USER / ADMIN_SERVICE_PASSWORD
"""
import hashlib
import hmac
import os
import re

DRIVER = os.getenv("DB_DRIVER", "odbc").lower()
ODBC_DRIVER = os.getenv("ODBC_DRIVER", "")
HOST = os.getenv("DB_HOST", "127.0.0.1")
PORT = int(os.getenv("DB_PORT", "3306"))
DB_NAME = os.getenv("DB_NAME", "order_management")
DEMO_PASSWORD = os.getenv("DEMO_ACCOUNT_PASSWORD", "DemoDb#2026")
ADMIN_USER = os.getenv("ADMIN_SERVICE_USER", "getir_app_admin")
ADMIN_PASSWORD = os.getenv("ADMIN_SERVICE_PASSWORD", "AdminDb#2026")


class DbError(Exception):
    """Readable database error (business-rule violations raised by triggers/procedures)."""


def _pick_odbc_driver():
    import pyodbc
    if ODBC_DRIVER:
        return ODBC_DRIVER
    names = pyodbc.drivers()
    for n in names:
        if "mysql" in n.lower():
            return n
    for n in names:
        if "mariadb" in n.lower():
            return n
    raise DbError("No MySQL ODBC driver found. Install MySQL Connector/ODBC and set ODBC_DRIVER.")


def connect(user, password):
    """Open an autocommit connection as the given database account (utf8mb4)."""
    try:
        if DRIVER == "odbc":
            import pyodbc
            cs = (f"DRIVER={{{_pick_odbc_driver()}}};SERVER={HOST};PORT={PORT};DATABASE={DB_NAME};"
                  f"UID={user};PWD={password};CHARSET=utf8mb4;")
            return pyodbc.connect(cs, autocommit=True)
        import mysql.connector
        return mysql.connector.connect(host=HOST, port=PORT, user=user, password=password,
                                       database=DB_NAME, charset="utf8mb4", autocommit=True,
                                       use_pure=True)  # pure-Python: avoids the C-extension/OpenSSL crash (macOS, Python 3.14)
    except DbError:
        raise
    except Exception as e:  # wrong password, unknown account, server down ...
        raise DbError(f"Could not connect as '{user}': {e}") from e


def _ph():
    return "?" if DRIVER == "odbc" else "%s"


def _clean(v):
    return v.decode("utf-8", "replace") if isinstance(v, (bytes, bytearray)) else v


def _error_text(exc):
    """Reduce driver noise to the message written by the trigger/procedure (SIGNAL ... MESSAGE_TEXT)."""
    text = exc.args[1] if len(exc.args) > 1 and isinstance(exc.args[1], str) else str(exc)
    text = re.sub(r"^(\s*\[[^\]]*\])+", "", text)        # ODBC: leading [45000] [driver] groups
    text = re.sub(r"(\s*\(\w*\))+\s*$", "", text)         # ODBC: trailing (1644) (SQLExecDirectW)
    m = re.match(r"^\d+ \(\w+\):\s*(.*)$", text)          # connector: "1644 (45000): message"
    if m:
        text = m.group(1)
    return text.strip() or str(exc)


def _cursor(conn):
    """Cursor on a live connection: reconnect transparently if the server dropped it."""
    if DRIVER != "odbc":
        try:
            conn.ping(reconnect=True, attempts=3, delay=1)
        except Exception:
            pass
    return conn.cursor()


def call(conn, proc, args=(), outs=0):
    """CALL proc(args..., @o0, @o1 ...). Returns (list_of_result_sets, tuple_of_out_values).

    A result set is a list of dicts. OUT parameters are read back through session variables, so the
    SELECT must run on the same connection (it does).
    """
    out_vars = [f"@o{i}" for i in range(outs)]
    marks = ", ".join([_ph()] * len(args) + out_vars)
    cur = _cursor(conn)
    try:
        cur.execute(f"CALL {proc}({marks})", tuple(args))
        sets = []
        while True:
            if cur.description:
                cols = [d[0] for d in cur.description]
                sets.append([{c: _clean(v) for c, v in zip(cols, row)} for row in cur.fetchall()])
            try:
                more = cur.nextset()
            except Exception:
                more = False
            if not more:
                break
        out_vals = ()
        if outs:
            cur.execute("SELECT " + ", ".join(out_vars))
            out_vals = tuple(_clean(v) for v in cur.fetchone())
        return sets, out_vals
    except Exception as e:
        raise DbError(_error_text(e)) from e
    finally:
        cur.close()


def query(conn, sql, params=()):
    """Run a SELECT on a view; `?`/`%s` placeholders are written as {} and converted here."""
    cur = _cursor(conn)
    try:
        cur.execute(sql.replace("{}", _ph()), tuple(params))
        cols = [d[0] for d in cur.description]
        return [{c: _clean(v) for c, v in zip(cols, row)} for row in cur.fetchall()]
    except Exception as e:
        raise DbError(_error_text(e)) from e
    finally:
        cur.close()


# ---------------- password hashes (format written by the data generator) ----------------
def verify_password(password, stored):
    """stored = pbkdf2_sha256$<iterations>$<salt>$<hex digest>"""
    try:
        algo, iters, salt, digest = stored.split("$")
        if algo != "pbkdf2_sha256":
            return False
        test = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), int(iters)).hex()
        return hmac.compare_digest(test, digest)
    except Exception:
        return False


def customer_login_name(customer_id):
    return f"getir_c_{int(customer_id)}"


def courier_login_name(courier_id):
    return f"getir_k_{int(courier_id)}"
