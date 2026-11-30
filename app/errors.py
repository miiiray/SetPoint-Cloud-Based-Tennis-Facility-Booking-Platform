"""
errors.py - MySQL hata kodlarını kullanıcıya gösterilecek Türkçe mesaja çevirir.

Hocanın istediği: 1062 (Unique) ve 1451/1452 (FK) hataları yakalanıp
kullanıcıya anlaşılır uyarı olarak gösterilmeli; uygulama çökmemeli.

Hata kaynakları:
  1644 -> trigger/procedure'deki SIGNAL. Mesaj zaten Türkçe ve kural numaralı,
          olduğu gibi gösterilir (örn. "Bu kort seçilen saatte dolu (BR-01).")
  1062 -> UNIQUE kısıtı (aynı e-posta, aynı telefon, aynı kort adı...)
  1451 -> bağlı kaydı olan satırı silmeye çalışma (FK, ON DELETE RESTRICT)
  1452 -> olmayan bir kayda bağlanmaya çalışma (FK)
  3819 -> CHECK kısıtı (fiyat > 0, telefon formatı, saat kuralları...)
  1142 / 1370 -> rolün yetkisi yok (tablo / procedure)
  1205 -> kilit bekleme süresi doldu (FOR UPDATE ile aynı anda işlem)
  2003 -> MySQL'e bağlanılamadı
"""
import mysql.connector

# UNIQUE kısıt adı -> mesaj
UNIQUE_MESSAGES = {
    "uq_customers_email": "Bu e-posta ile zaten bir hesap var.",
    "uq_customers_phone": "Bu telefon numarası başka bir hesapta kayıtlı.",
    "uq_staff_email": "Bu e-posta başka bir personelde kayıtlı.",
    "uq_courts_name": "Bu isimde bir kort zaten var.",
    "uq_reasons_name": "Bu isimde bir bakım sebebi zaten var.",
    "PRIMARY": "Bu kişi zaten bu rezervasyonda.",
}

# CHECK kısıt adı -> mesaj
CHECK_MESSAGES = {
    "ck_customers_email": "E-posta adresi geçerli değil.",
    "ck_customers_phone": "Telefon +90 ile başlamalı ve sadece rakam içermeli (örn. +905551112233).",
    "ck_staff_email": "E-posta adresi geçerli değil.",
    "ck_courts_price": "Fiyat 0'dan büyük olmalı.",
    "ck_res_order": "Bitiş saati başlangıçtan sonra olmalı.",
    "ck_res_full_hour": "Rezervasyon tam saatte başlayıp bitmeli.",
    "ck_res_duration": "Rezervasyon 1 ile 3 saat arasında olmalı.",
    "ck_res_same_day": "Rezervasyon aynı gün içinde bitmeli.",
    "ck_res_hours": "Kortlar 08:00 - 23:00 arası açık.",
    "ck_pay_online_card": "Online ödeme sadece kartla yapılabilir.",
    "ck_mb_order": "Bakımın bitişi başlangıçtan sonra olmalı.",
    "ck_inv_price": "Fiyat 0'dan büyük olmalı.",
}


def to_message(err: Exception) -> str:
    """Herhangi bir hatayı kullanıcı mesajına çevirir."""
    if not isinstance(err, mysql.connector.Error):
        return "Beklenmeyen bir hata oluştu. Lütfen tekrar dene."

    code, text = err.errno, (err.msg or "")

    if code == 1644:                       # SIGNAL SQLSTATE '45000'
        return text
    if code == 1062:
        for key, msg in UNIQUE_MESSAGES.items():
            if key in text:
                return msg
        return "Bu kayıt zaten var."
    if code == 1451:
        return "Bu kayda bağlı başka kayıtlar olduğu için silinemez. Pasif yapmayı ya da arşivlemeyi dene."
    if code == 1452:
        return "Seçilen kayıt artık yok (başka bir ekrandan silinmiş olabilir). Sayfayı yenileyip tekrar seç."
    if code == 3819:
        for key, msg in CHECK_MESSAGES.items():
            if key in text:
                return msg
        return "Girilen bilgi kurallara uymuyor."
    if code in (1142, 1370, 1044, 1045):
        return "Bu işlem için yetkin yok."
    if code == 1205:
        return "Sistem şu an aynı kayıt üzerinde başka bir işlem yapıyor. Birkaç saniye sonra tekrar dene."
    if code in (1292, 1366, 1406, 1048, 1265):
        return "Girilen bilgilerden biri hatalı ya da eksik."
    if code in (2003, 2005, 2013):
        return "Veritabanına bağlanılamadı. MySQL çalışıyor mu?"
    return f"Veritabanı hatası ({code})."
