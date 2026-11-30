"""
db.py - Uygulamanın MySQL'e bağlandığı TEK yer.

Mantık:
  * Her rolün kendi MySQL hesabı var (02b_logic.sql, Bölüm D):
        müşteri sitesi -> sp_app   (role_app)
        Reception      -> sp_elif  (role_reception)
        Accounting     -> sp_zehra (role_accounting)
        Manager        -> sp_selin (role_manager)
  * Uygulama, giriş yapan kişinin rolüne göre o hesapla bağlanır.
    Böylece bir hata olsa bile MySQL, o rolün yetkisi dışındaki işi kendisi reddeder
    (1142 / 1370). Güvenlik uygulamaya değil veritabanına dayanır.
  * Kurallar burada YOK. Burada sadece "şu procedure'ü çağır / şu view'dan oku" var.
    Hiçbir rol tabloya doğrudan yazamaz (BR-14): bütün yazma işleri call() ile procedure'dür.
    Kural ihlali olursa MySQL hata döner, errors.py onu Türkçe mesaja çevirir.
"""
import os
from decimal import Decimal

import mysql.connector
from dotenv import load_dotenv

load_dotenv()  # .env dosyasındaki ayarları ortam değişkenlerine yükler

# rol adı -> (.env'deki kullanıcı anahtarı, şifre anahtarı)
ACCOUNTS = {
    "app":        ("DB_APP_USER", "DB_APP_PASSWORD"),
    "Reception":  ("DB_RECEPTION_USER", "DB_RECEPTION_PASSWORD"),
    "Accounting": ("DB_ACCOUNTING_USER", "DB_ACCOUNTING_PASSWORD"),
    "Manager":    ("DB_MANAGER_USER", "DB_MANAGER_PASSWORD"),
}


def connect(role: str):
    """Rolün MySQL hesabıyla yeni bir bağlantı açar."""
    user_key, pass_key = ACCOUNTS[role]
    return mysql.connector.connect(
        host=os.getenv("DB_HOST", "localhost"),
        port=int(os.getenv("DB_PORT", "3306")),
        database=os.getenv("DB_NAME", "setpoint"),
        user=os.getenv(user_key),
        password=os.getenv(pass_key),
        autocommit=True,       # tek adımlık işler hemen kalıcı olsun;
                               # çok adımlı işler procedure içinde kendi transaction'ını açar
        use_pure=True,         # saf Python sürücüsü: her Mac'te aynı davranır
        time_zone="+03:00",    # BR-18: NOW() her zaman Europe/Istanbul saatiyle çalışsın
    )


def _clean(value):
    """MySQL'den gelen bytes değerleri metne çevirir."""
    if isinstance(value, (bytes, bytearray)):
        return value.decode("utf-8")
    return value


def query(role: str, sql: str, params: tuple = ()) -> list[dict]:
    """SELECT çalıştırır, satırları sözlük listesi olarak döner.
    Parametreler %s ile verilir: SQL injection'a karşı sürücü kaçışlar."""
    conn = connect(role)
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        rows = cur.fetchall()
        return [{k: _clean(v) for k, v in r.items()} for r in rows]
    finally:
        conn.close()


def query_one(role: str, sql: str, params: tuple = ()) -> dict | None:
    rows = query(role, sql, params)
    return rows[0] if rows else None


def call(role: str, proc: str, args: list) -> tuple[list, list[list[dict]]]:
    """Stored procedure çağırır: CALL proc(args...).

    Döner:
      out  -> procedure çalıştıktan sonraki parametre listesi (OUT değerleri burada)
      sets -> procedure'ün SELECT ile döndürdüğü sonuç tabloları
    """
    conn = connect(role)
    try:
        cur = conn.cursor()
        out = cur.callproc(proc, args)
        sets = []
        for result in cur.stored_results():
            cols = [d[0] for d in result.description]
            sets.append([{c: _clean(v) for c, v in zip(cols, row)} for row in result.fetchall()])
        return [_clean(v) for v in out], sets
    finally:
        conn.close()


def money(value) -> str:
    """2400.00 -> '2.400,00' (Türkçe para biçimi)."""
    if value is None:
        return "-"
    v = Decimal(value).quantize(Decimal("0.01"))
    whole, frac = f"{v:,.2f}".split(".")
    return whole.replace(",", ".") + "," + frac
