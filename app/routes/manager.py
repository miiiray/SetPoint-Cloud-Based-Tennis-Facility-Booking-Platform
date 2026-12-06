"""
manager.py - Yönetici paneli. MySQL hesabı: sp_selin (role_manager)

BR-14: Manager da tablolara doğrudan yazamaz; bütün değişiklikler procedure ile.

  GET  /yonetim                         canlı analitik panel: 03_business_queries.sql'deki Q1-Q7
  GET  /yonetim/rezervasyonlar          yaklaşan rezervasyonlar (v_reservation_status)
  POST /yonetim/rezervasyonlar/{id}/iptal  tesis iptali: sp_cancel_reservation(..., 'Facility Decision', NULL, Manager) (BR-05)
  GET  /yonetim/finans                  günlük / aylık / yıllık finans raporu (BR-19)
  GET  /yonetim/kortlar                 Courts                                   (READ)
  POST /yonetim/kortlar                 sp_add_court        (CREATE; 1062 aynı ad, 3819 fiyat)
  POST /yonetim/kortlar/{id}            sp_update_court     (UPDATE)
  POST /yonetim/kortlar/{id}/durum      sp_set_court_status (silme yerine kapatma, BR-12/BR-16)
  GET  /yonetim/bakim                   v_maintenance_list + Maintenance_Reasons
  POST /yonetim/bakim                   sp_create_maintenance (çakışanları iptal eder, BR-06; olmayan sebep -> 1452)
  POST /yonetim/bakim/{id}/arsiv        sp_archive_maintenance (BR-13)
  POST /yonetim/sebepler                sp_add_reason        (1062 aynı ad)
  POST /yonetim/sebepler/{id}/durum     sp_set_reason_active
  POST /yonetim/sebepler/{id}/sil       sp_delete_reason     (DELETE; kullanılmışsa FK -> 1451)
  GET/POST /yonetim/personel ...        v_staff_list + sp_add_staff / sp_update_staff / sp_set_staff_active (BR-15)
  GET  /yonetim/musteriler              v_customers_masked
  POST /yonetim/musteriler/{id}/anonim  sp_anonymize_customer (KVKK, BR-17)

Not: Manager'ın Customers/Reservations tablolarına yetkisi yok. Bu yüzden panel
sorgularında Customers yerine v_customers_masked, Reservations yerine
v_reservation_status kullanılır (03_business_queries.sql'deki sorguların aynı mantığı).
"""
import bcrypt
import mysql.connector
from fastapi import APIRouter, Depends, Form, Request
from fastapi.responses import RedirectResponse

from ..db import call, query
from ..errors import to_message
from ..web import flash, render, staff_of, today
from .accounting import finance_csv_response, finance_data

router = APIRouter(prefix="/yonetim")
ROLE = "Manager"
me = staff_of(ROLE)


def run(request: Request, ok: str, proc: str, args: list):
    """Procedure'ü çağırır; başarıda yeşil, hatada kırmızı mesaj bırakır."""
    try:
        out, _ = call(ROLE, proc, args)
        flash(request, "ok", ok)
        return out
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))
        return None


def to_price(text: str) -> str:
    """'375,50' -> '375.50' (Türkçe virgülü kabul et)."""
    return text.strip().replace(",", ".")


# ------------------------------------------------------------------ PANEL
@router.get("")
def dashboard(request: Request, user=Depends(me)):
    ay = today().strftime("%Y-%m")

    kpi = query(ROLE, """
        SELECT
          (SELECT COALESCE(SUM(Net_Collected), 0) FROM v_finance_monthly WHERE Month = %s) AS net_ay,
          (SELECT COUNT(*) FROM v_reservation_status WHERE DATE_FORMAT(Start_Time, '%Y-%m') = %s) AS rez_ay,
          (SELECT ROUND(100 * AVG(Status = 'Cancelled')) FROM v_reservation_status) AS iptal_orani,
          (SELECT COUNT(*) FROM v_reservation_status WHERE Status = 'No_Show') AS gelmedi,
          (SELECT COUNT(*) FROM v_customers_masked WHERE Is_Active = TRUE) AS aktif_uye""", (ay, ay))[0]

    # Q1 - Yaklaşan rezervasyonlar (çoklu JOIN)
    q1 = query(ROLE, """
        SELECT s.Reservation_ID, s.Start_Time, s.Duration_Hours, co.Court_Name,
               CONCAT(cu.First_Name, ' ', cu.Last_Name) AS Customer_Name, s.Player_Count,
               t.Invoice_Number, t.Grand_Total, ps.Payment_Status
        FROM v_reservation_status s
        JOIN v_customers_masked cu    ON cu.Customer_ID   = s.Customer_ID
        JOIN Courts co                ON co.Court_ID      = s.Court_ID
        LEFT JOIN v_invoice_totals t  ON t.Reservation_ID = s.Reservation_ID
        LEFT JOIN v_payment_status ps ON ps.Invoice_Number = t.Invoice_Number
        WHERE s.Status = 'Upcoming'
        ORDER BY s.Start_Time
        LIMIT 8""")

    # Q2 - Kort bazında gelir (GROUP BY + HAVING)
    q2 = query(ROLE, """
        SELECT co.Court_Name, COUNT(*) AS Paid_Count, SUM(s.Duration_Hours) AS Hours, SUM(ps.Amount) AS Revenue
        FROM v_payment_status ps
        JOIN v_reservation_status s ON s.Reservation_ID = ps.Reservation_ID
        JOIN Courts co              ON co.Court_ID      = s.Court_ID
        WHERE ps.Payment_Status = 'Paid'
        GROUP BY co.Court_ID, co.Court_Name
        HAVING COUNT(*) >= 3
        ORDER BY Revenue DESC""")

    # Q3 - En çok harcayan üyeler (RANK, eşitlikler aynı sırada)
    q3 = query(ROLE, """
        SELECT Sira, Musteri, Rezervasyon, Toplam FROM (
          SELECT RANK() OVER (ORDER BY SUM(ps.Amount) DESC) AS Sira,
                 CONCAT(cu.First_Name, ' ', cu.Last_Name)  AS Musteri,
                 COUNT(*) AS Rezervasyon, SUM(ps.Amount) AS Toplam
          FROM v_payment_status ps
          JOIN v_reservation_status s ON s.Reservation_ID = ps.Reservation_ID
          JOIN v_customers_masked cu  ON cu.Customer_ID   = s.Customer_ID
          WHERE ps.Payment_Status = 'Paid'
          GROUP BY cu.Customer_ID, cu.First_Name, cu.Last_Name
        ) AS siralama
        WHERE Sira <= 3
        ORDER BY Sira, Musteri""")

    # Q4 - Aylık net gelir ve önceki aya göre değişim (LAG)
    q4 = query(ROLE, """
        SELECT Month, Net_Collected,
               LAG(Net_Collected) OVER w AS Prev,
               ROUND((Net_Collected - LAG(Net_Collected) OVER w) / LAG(Net_Collected) OVER w * 100, 1) AS Change_Pct
        FROM v_finance_monthly
        WINDOW w AS (ORDER BY Month)
        ORDER BY Month""")

    # Q5 - Günlük net ve ay içi birikim (SUM OVER + PARTITION BY)
    q5 = query(ROLE, """
        SELECT Event_Date, Net_Collected,
               SUM(Net_Collected) OVER (PARTITION BY DATE_FORMAT(Event_Date, '%Y-%m')
                                        ORDER BY Event_Date) AS Month_Running
        FROM v_finance_daily
        ORDER BY Event_Date DESC
        LIMIT 7""")

    # Q6 - Gelmeyen üyeler (CTE)
    q6 = query(ROLE, """
        WITH gecmis AS (
          SELECT Customer_ID, Status FROM v_reservation_status
          WHERE Status IN ('Completed', 'No_Show')
        ),
        ozet AS (
          SELECT Customer_ID, COUNT(*) AS Toplam, SUM(Status = 'No_Show') AS Gelmedigi
          FROM gecmis GROUP BY Customer_ID
        )
        SELECT CONCAT(cu.First_Name, ' ', cu.Last_Name) AS Musteri, o.Toplam, o.Gelmedigi,
               ROUND(o.Gelmedigi / o.Toplam * 100) AS Yuzde
        FROM ozet o
        JOIN v_customers_masked cu ON cu.Customer_ID = o.Customer_ID
        WHERE o.Gelmedigi > 0
        ORDER BY Yuzde DESC, o.Gelmedigi DESC""")

    # Q7 - Saatlere göre yoğunluk
    q7 = query(ROLE, """
        SELECT HOUR(Start_Time) AS Saat, COUNT(*) AS Rezervasyon, SUM(Player_Count) AS Oyuncu
        FROM v_reservation_status
        WHERE Status <> 'Cancelled'
        GROUP BY HOUR(Start_Time)
        ORDER BY Saat""")

    by_hour = {r["Saat"]: r["Rezervasyon"] for r in q7}
    hours = [{"h": h, "n": by_hour.get(h, 0)} for h in range(8, 23)]
    return render(request, "yonetim_panel.html", kpi=kpi, q1=q1, q2=q2, q3=q3, q4=q4, q5=q5, q6=q6,
                  hours=hours, max_hour=max([x["n"] for x in hours] + [1]),
                  max_rev=max([float(r["Revenue"]) for r in q2] + [1]),
                  max_month=max([float(r["Net_Collected"]) for r in q4] + [1]))


# ------------------------------------------------------------------ REZERVASYONLAR / TESİS İPTALİ
@router.get("/rezervasyonlar")
def reservations_page(request: Request, user=Depends(me)):
    rows = query(ROLE, """
        SELECT s.Reservation_ID, s.Start_Time, s.End_Time, s.Duration_Hours, s.Player_Count, s.Status,
               co.Court_Name, CONCAT(c.First_Name, ' ', c.Last_Name) AS Customer_Name,
               t.Invoice_Number, t.Grand_Total
        FROM v_reservation_status s
        JOIN Courts co               ON co.Court_ID      = s.Court_ID
        JOIN v_customers_masked c    ON c.Customer_ID    = s.Customer_ID
        LEFT JOIN v_invoice_totals t ON t.Reservation_ID = s.Reservation_ID
        WHERE s.Status = 'Upcoming'
        ORDER BY s.Start_Time""")
    return render(request, "yonetim_rezervasyonlar.html", rows=rows)


@router.post("/rezervasyonlar/{res_id}/iptal")
def facility_cancel(request: Request, res_id: int, user=Depends(me)):
    """BR-05: Manager her zaman (başlamadan önce) iptal edebilir; iptali yapan personel ve sebep
    kaydedilir, ödeme muhasebenin bekleyen iadelerine düşer (%100 iade)."""
    run(request, f"#{res_id} tesis tarafından iptal edildi; iadesi muhasebeye düştü.",
        "sp_cancel_reservation", [res_id, "Facility Decision", None, user["id"]])
    return RedirectResponse("/yonetim/rezervasyonlar", status_code=303)


# ------------------------------------------------------------------ FİNANS (BR-19)
@router.get("/finans")
def finance_page(request: Request, user=Depends(me)):
    return render(request, "muhasebe_finans.html", active="finans", csv_url="/yonetim/finans.csv",
                  **finance_data(ROLE))


@router.get("/finans.csv")
def finance_csv(request: Request, user=Depends(me)):
    return finance_csv_response(ROLE)


# ------------------------------------------------------------------ KORTLAR (BR-12)
@router.get("/kortlar")
def courts_page(request: Request, user=Depends(me)):
    courts = query(ROLE, """
        SELECT co.Court_ID, co.Court_Name, co.Price_Per_Person_Hour, co.Status,
               (SELECT COUNT(*) FROM v_reservation_status s
                 WHERE s.Court_ID = co.Court_ID AND s.Status = 'Upcoming') AS Upcoming
        FROM Courts co ORDER BY co.Court_ID""")
    return render(request, "yonetim_kortlar.html", courts=courts)


@router.post("/kortlar")
def court_create(request: Request, ad: str = Form(...), fiyat: str = Form(...), durum: str = Form("Active"),
                 user=Depends(me)):
    run(request, f"{ad} eklendi.", "sp_add_court", [ad, to_price(fiyat), durum, None])
    return RedirectResponse("/yonetim/kortlar", status_code=303)


@router.post("/kortlar/{court_id}")
def court_update(request: Request, court_id: int, ad: str = Form(...), fiyat: str = Form(...),
                 user=Depends(me)):
    run(request, "Kort güncellendi. Eski faturalar etkilenmez (fiyat faturaya kopyalanmıştı).",
        "sp_update_court", [court_id, ad, to_price(fiyat)])
    return RedirectResponse("/yonetim/kortlar", status_code=303)


@router.post("/kortlar/{court_id}/durum")
def court_toggle(request: Request, court_id: int, durum: str = Form(...), user=Depends(me)):
    # Gelecekte aktif rezervasyonu olan kort kapatılamaz: trigger (BR-12)
    run(request, "Kort durumu değişti.", "sp_set_court_status", [court_id, durum])
    return RedirectResponse("/yonetim/kortlar", status_code=303)


# ------------------------------------------------------------------ BAKIM (BR-06, BR-13)
@router.get("/bakim")
def maintenance_page(request: Request, user=Depends(me)):
    blocks = query(ROLE, "SELECT * FROM v_maintenance_list ORDER BY Archived_At IS NOT NULL, Start_Time DESC")
    courts = query(ROLE, "SELECT Court_ID, Court_Name FROM Courts ORDER BY Court_ID")
    reasons = query(ROLE, "SELECT * FROM Maintenance_Reasons ORDER BY Reason_Name")
    return render(request, "yonetim_bakim.html", blocks=blocks, courts=courts, reasons=reasons)


@router.post("/bakim")
def maintenance_create(request: Request, kort: int = Form(...), sebep: int = Form(...),
                       baslangic: str = Form(...), bitis: str = Form(...), user=Depends(me)):
    # datetime-local "2026-12-20T10:00" ya da "2026-12-20T10:00:00" gönderebilir
    start = baslangic.replace("T", " ")[:16] + ":00"
    end = bitis.replace("T", " ")[:16] + ":00"
    try:
        out, _ = call(ROLE, "sp_create_maintenance", [kort, sebep, start, end, user["id"], None, None])
        flash(request, "ok", f"Bakım #{out[5]} oluşturuldu · {out[6]} rezervasyon 'Bakım' sebebiyle iptal edildi.")
    except mysql.connector.Error as e:
        if e.errno == 1452:
            # Sebep, bu sayfa açıkken başka bir sekmeden silindiyse FK (fk_mb_reason) reddeder
            flash(request, "err", "Seçilen bakım sebebi artık yok (silinmiş). Sayfayı yenileyip "
                                  "listeden tekrar seç. (MySQL 1452)")
        else:
            flash(request, "err", to_message(e))
    return RedirectResponse("/yonetim/bakim", status_code=303)


@router.post("/bakim/{block_id}/arsiv")
def maintenance_archive(request: Request, block_id: int, user=Depends(me)):
    run(request, f"Bakım #{block_id} arşivlendi.", "sp_archive_maintenance", [block_id, user["id"]])
    return RedirectResponse("/yonetim/bakim", status_code=303)


@router.post("/sebepler")
def reason_create(request: Request, ad: str = Form(...), user=Depends(me)):
    run(request, f"'{ad}' eklendi.", "sp_add_reason", [ad, None])
    return RedirectResponse("/yonetim/bakim", status_code=303)


@router.post("/sebepler/{reason_id}/sil")
def reason_delete(request: Request, reason_id: int, user=Depends(me)):
    """Gerçek DELETE. Hiç kullanılmamış sebep silinir.
    Bir bakım kaydında kullanılmışsa FK (fk_mb_reason, ON DELETE RESTRICT) MySQL 1451 verir."""
    try:
        call(ROLE, "sp_delete_reason", [reason_id])
        flash(request, "ok", "Sebep silindi.")
    except mysql.connector.Error as e:
        if e.errno == 1451:
            flash(request, "err", "Bu sebep bakım kayıtlarında kullanılmış, silinemez. "
                                  "Bunun yerine pasif yapabilirsin. (MySQL 1451)")
        else:
            flash(request, "err", to_message(e))
    return RedirectResponse("/yonetim/bakim", status_code=303)


@router.post("/sebepler/{reason_id}/durum")
def reason_toggle(request: Request, reason_id: int, aktif: int = Form(...), user=Depends(me)):
    run(request, "Sebep durumu değişti.", "sp_set_reason_active", [reason_id, aktif])
    return RedirectResponse("/yonetim/bakim", status_code=303)


# ------------------------------------------------------------------ PERSONEL (BR-15)
@router.get("/personel")
def staff_page(request: Request, duzenle: int = 0, user=Depends(me)):
    staff = query(ROLE, "SELECT * FROM v_staff_list ORDER BY Is_Active DESC, Role, First_Name")
    edit = next((s for s in staff if s["Staff_ID"] == duzenle), None)
    return render(request, "yonetim_personel.html", staff=staff, edit=edit)


@router.post("/personel")
def staff_create(request: Request, ad: str = Form(...), soyad: str = Form(...), email: str = Form(...),
                 rol: str = Form(...), sifre: str = Form(...), user=Depends(me)):
    if len(sifre) < 8:
        flash(request, "err", "Geçici şifre en az 8 karakter olmalı.")
        return RedirectResponse("/yonetim/personel", status_code=303)
    hashed = bcrypt.hashpw(sifre.encode(), bcrypt.gensalt()).decode()   # şifre hash'lenerek saklanır
    run(request, f"{ad} {soyad} eklendi.", "sp_add_staff", [ad, soyad, email, rol, hashed, None])
    return RedirectResponse("/yonetim/personel", status_code=303)


@router.post("/personel/{staff_id}")
def staff_update(request: Request, staff_id: int, ad: str = Form(...), soyad: str = Form(...),
                 email: str = Form(...), rol: str = Form(...), user=Depends(me)):
    # Son aktif Manager'ın rolü değiştirilemez: trigger (BR-15)
    run(request, "Personel güncellendi.", "sp_update_staff", [staff_id, ad, soyad, email, rol])
    return RedirectResponse("/yonetim/personel", status_code=303)


@router.post("/personel/{staff_id}/durum")
def staff_toggle(request: Request, staff_id: int, aktif: int = Form(...), user=Depends(me)):
    # Son aktif Manager pasif yapılamaz: trigger (BR-15)
    run(request, "Personel durumu değişti.", "sp_set_staff_active", [staff_id, aktif])
    return RedirectResponse("/yonetim/personel", status_code=303)


# ------------------------------------------------------------------ MÜŞTERİLER (BR-17)
@router.get("/musteriler")
def customers_page(request: Request, ara: str = "", user=Depends(me)):
    rows = query(ROLE, "SELECT * FROM v_customers_masked "
                       "WHERE CONCAT(First_Name, ' ', Last_Name) LIKE %s ORDER BY Customer_ID",
                 (f"%{ara.strip()}%",))
    return render(request, "yonetim_musteriler.html", rows=rows, ara=ara)


@router.post("/musteriler/{customer_id}/anonim")
def customer_anonymize(request: Request, customer_id: int, onay: str = Form(""), user=Depends(me)):
    norm = onay.strip().upper().replace("İ", "I").replace("Ş", "S")
    if norm != "ANONIMLESTIR":
        flash(request, "err", "Onay için kutuya ANONİMLEŞTİR yazmalısın.")
    else:
        run(request, f"Müşteri #{customer_id} anonimleştirildi.",
            "sp_anonymize_customer", [customer_id, user["id"]])
    return RedirectResponse("/yonetim/musteriler", status_code=303)
