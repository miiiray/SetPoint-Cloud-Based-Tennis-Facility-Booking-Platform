"""
reception.py - Resepsiyon paneli. MySQL hesabı: sp_elif (role_reception)

  GET  /resepsiyon                    günün takvimi: v_reservation_status + v_customers_masked
                                      + v_checkin_status + v_invoice_totals/v_payment_status + v_maintenance_list
  POST /resepsiyon/checkin/{id}       sp_check_in
  GET  /resepsiyon/rezervasyon        müşteri arama (maskeli) + form
  POST /resepsiyon/rezervasyon        sp_book_and_pay(..., 'Desk', Card/Cash, personel)
  POST /resepsiyon/musteri            sp_register_customer (tesiste yeni üye)

İptal yok: BR-05'e göre rezervasyonu sadece sahibi müşteri (kendi hesabından)
ya da Manager (tesis iptali) iptal edebilir; Reception'ın bu yetkisi yok (BR-14).
"""
import secrets
from datetime import date

import bcrypt
import mysql.connector
from fastapi import APIRouter, Depends, Form, Request
from fastapi.responses import RedirectResponse

from ..db import call, query
from ..errors import to_message
from ..web import flash, now, render, staff_of, today

router = APIRouter(prefix="/resepsiyon")
ROLE = "Reception"
me = staff_of(ROLE)


@router.get("")
def today_page(request: Request, gun: str = "", user=Depends(me)):
    day = date.fromisoformat(gun) if gun else today()
    courts = query(ROLE, "SELECT Court_ID, Court_Name, Status FROM Courts ORDER BY Court_ID")
    rows = query(ROLE, """
        SELECT s.Reservation_ID, s.Customer_ID, s.Court_ID, s.Start_Time, s.End_Time,
               s.Duration_Hours, s.Player_Count, s.Status,
               c.First_Name, c.Last_Name, c.Email_Masked, c.Phone_Masked,
               k.Checked_In_At, ps.Payment_Status
        FROM v_reservation_status s
        JOIN v_customers_masked c     ON c.Customer_ID    = s.Customer_ID
        JOIN v_checkin_status k       ON k.Reservation_ID = s.Reservation_ID
        LEFT JOIN v_invoice_totals t  ON t.Reservation_ID = s.Reservation_ID
        LEFT JOIN v_payment_status ps ON ps.Invoice_Number = t.Invoice_Number
        WHERE DATE(s.Start_Time) = %s
        ORDER BY s.Start_Time""", (day,))
    maint = query(ROLE, "SELECT Court_ID, Reason_Name, Start_Time, End_Time FROM v_maintenance_list "
                        "WHERE DATE(Start_Time) = %s AND Archived_At IS NULL", (day,))
    active = [r for r in rows if r["Status"] != "Cancelled"]
    kpi = {
        "toplam": len(active),
        "checkin": sum(1 for r in active if r["Checked_In_At"]),
        "bekleyen": sum(1 for r in active if r["Status"] == "Upcoming" and not r["Checked_In_At"]),
        "gelmedi": sum(1 for r in active if r["Status"] == "No_Show"),
    }
    return render(request, "resepsiyon_bugun.html", day=day, courts=courts, rows=rows, maint=maint,
                  kpi=kpi, now=now(), is_today=(day == today()))


@router.post("/checkin/{res_id}")
def check_in(request: Request, res_id: int, gun: str = Form(""), user=Depends(me)):
    try:
        call(ROLE, "sp_check_in", [res_id, user["id"]])
        flash(request, "ok", f"#{res_id} için check-in yapıldı.")
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))      # BR-07: 15 dk penceresi, iptal, tekrar check-in
    return RedirectResponse(f"/resepsiyon?gun={gun}", status_code=303)


@router.get("/rezervasyon")
def desk_page(request: Request, ara: str = "", musteri: int = 0, user=Depends(me)):
    results = []
    if ara.strip():
        like = f"%{ara.strip()}%"
        results = query(ROLE, "SELECT * FROM v_customers_masked "
                              "WHERE CONCAT(First_Name, ' ', Last_Name) LIKE %s "
                              "ORDER BY First_Name LIMIT 20", (like,))
    chosen = None
    if musteri:
        chosen = next(iter(query(ROLE, "SELECT * FROM v_customers_masked WHERE Customer_ID = %s",
                                 (musteri,))), None)
    courts = query(ROLE, "SELECT Court_ID, Court_Name, Status FROM Courts "
                         "WHERE Status = 'Active' ORDER BY Court_ID")
    prices = query(ROLE, "SELECT Court_ID, Price_Per_Person_Hour FROM Courts")
    return render(request, "resepsiyon_rez.html", ara=ara, results=results, chosen=chosen,
                  courts=courts, prices={p["Court_ID"]: float(p["Price_Per_Person_Hour"]) for p in prices},
                  today=today().isoformat())


@router.post("/rezervasyon")
def desk_book(request: Request, musteri: int = Form(...), kort: int = Form(...), gun: str = Form(...),
              saat: int = Form(...), sure: int = Form(...), yontem: str = Form("Card"),
              k1: str = Form(""), k2: str = Form(""), k3: str = Form(""), user=Depends(me)):
    back = RedirectResponse(f"/resepsiyon/rezervasyon?musteri={musteri}", status_code=303)
    try:
        ids = []
        for email in (k1, k2, k3):
            if email.strip():
                out, _ = call(ROLE, "sp_find_customer_by_email", [email, None, None])
                if out[1] is None:
                    flash(request, "err", f"{email} e-postası ile kayıtlı üye bulunamadı.")
                    return back
                ids.append(str(out[1]))
        out, _ = call(ROLE, "sp_book_and_pay",
                      [musteri, kort, f"{gun} {saat:02d}:00:00", sure, ",".join(ids),
                       "Desk", yontem, user["id"], None, None])
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))
        return back
    flash(request, "ok", f"Rezervasyon #{out[8]} oluşturuldu · Fatura {out[9]} · Ödeme masada alındı.")
    return RedirectResponse(f"/resepsiyon?gun={gun}", status_code=303)


@router.post("/musteri")
def desk_register(request: Request, ad: str = Form(...), soyad: str = Form(...), email: str = Form(...),
                  telefon: str = Form(...), dogum: str = Form(...), user=Depends(me)):
    # Tesiste kayıt: geçici şifre üretilir, müşteri sonra kendi belirler
    temp = secrets.token_urlsafe(8)
    hashed = bcrypt.hashpw(temp.encode(), bcrypt.gensalt()).decode()
    try:
        out, _ = call(ROLE, "sp_register_customer", [ad, soyad, email, telefon, dogum, hashed, None])
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))
        return RedirectResponse("/resepsiyon/rezervasyon", status_code=303)
    flash(request, "ok", f"{ad} {soyad} kaydedildi. Geçici şifre: {temp}")
    return RedirectResponse(f"/resepsiyon/rezervasyon?musteri={out[6]}", status_code=303)
