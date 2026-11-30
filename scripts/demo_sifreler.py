"""
Demo şifrelerini ayarlar (sadece yerel deneme için).

02_data_seed.sql'deki müşteri ve personelin Password_Hash alanı yer tutucu ('xxx...').
Bu script hepsine gerçek bir bcrypt hash'i yazar; böylece siteye giriş yapılabilir.

Çalıştırma (proje klasöründe, sanal ortam açıkken):
    python scripts/demo_sifreler.py
MySQL root şifresini sorar. Bittiğinde herkesin şifresi:  Setpoint.123
01 -> 02 -> 02b yeniden çalıştırılırsa bu script de tekrar çalıştırılmalı.
"""
import getpass
import os

import bcrypt
import mysql.connector
from dotenv import load_dotenv

load_dotenv()
DEMO = "Setpoint.123"

conn = mysql.connector.connect(
    host=os.getenv("DB_HOST", "localhost"),
    port=int(os.getenv("DB_PORT", "3306")),
    database=os.getenv("DB_NAME", "setpoint"),
    user=os.getenv("DB_ROOT_USER", "root"),
    password=getpass.getpass("MySQL root şifresi: "),
    autocommit=True,
    use_pure=True,
)
cur = conn.cursor()
hashed = bcrypt.hashpw(DEMO.encode(), bcrypt.gensalt()).decode()

# Anonimleştirilmiş müşteriye dokunma (onun şifresi bilerek geçersiz)
cur.execute("UPDATE Customers SET Password_Hash = %s WHERE Phone NOT LIKE %s", (hashed, "ANON%"))
print(f"Müşteri: {cur.rowcount} kişi")
cur.execute("UPDATE Staff SET Password_Hash = %s", (hashed,))
print(f"Personel: {cur.rowcount} kişi")
conn.close()
print(f"Tamam. Herkesin şifresi: {DEMO}")
