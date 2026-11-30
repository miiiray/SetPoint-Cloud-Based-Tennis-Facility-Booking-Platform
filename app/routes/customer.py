"""
customer.py - Giriş yapmış müşterinin sayfaları. MySQL hesabı: sp_app (role_app)

  GET  /kort-ayir                     Courts + v_court_schedule (dolu/bakım saatleri)
  POST /kort-ayir                     test kartı kontrolü + sp_find_customer_by_email + sp_book_and_pay
  GET  /rezervasyonlarim              sp_my_reservations
  POST /rezervasyonlarim/{id}/iptal   sp_cancel_reservation(..., 'Customer Request', ...)
  GET  /fatura/{id}                   sp_my_invoice
  GET  /profil   POST /profil         sp_get_customer_profile / sp_update_customer
  POST /profil/pasif                  sp_deactivate_customer
"""
import re
from datetime import date, timedelta

import mysql.connector
from fastapi import APIRouter, Depends, Form, Request
from fastapi.responses import RedirectResponse

from ..db import call, query
from ..errors import to_message
from ..web import GUNLER, current_customer, flash, now, render, today

router = APIRouter()


def build_slots(court_id: int, day: date) -> list[dict]:
    """08:00-22:00 başlangıç saatleri için kutucuk listesi: Boş / Dolu / Bakım / Geçti.
    Doluluk bilgisi v_court_schedule view'ından gelir (kimin aldığı görünmez, BR-17)."""
    busy = query("app", "SELECT Start_Time, End_Time, Busy_Type FROM v_court_schedule "
                        "WHERE Court_ID = %s AND DATE(Start_Time) = %s", (court_id, day))
    current = now()
    slots = []
    for h in range(8, 23):
        start = current.replace(year=day.year, month=day.month, day=day.day, hour=h, minute=0,
                                second=0, microsecond=0)
        state = "Boş"
        for b in busy:
            if b["Start_Time"] <= start < b["End_Time"]:
                state = "Bakım" if b["Busy_Type"] == "Maintenance" else "Dolu"
        if start <= current:
            state = "Geçti"
        slots.append({"hour": h, "state": state})
    return slots


@router.get("/kort-ayir")
def book_page(request: Request, kort: int = 0, gun: str = "", user=Depends(current_customer)):
    courts = query("app", "SELECT Court_ID, Court_Name, Price_Per_Person_Hour, Status "
                          "FROM Courts ORDER BY Court_ID")
    active = [c for c in courts if c["Status"] == "Active"]
    selected = next((c for c in active if c["Court_ID"] == kort), active[0] if active else None)

    day = date.fromisoformat(gun) if gun else today()
    days = [today() + timedelta(days=i) for i in range(14)]
    slots = build_slots(selected["Court_ID"], day) if selected else []
    return render(request, "kort_ayir.html", courts=courts, selected=selected, day=day,
                  days=days, slots=slots, gunler=GUNLER)


# BR-08: Online ödeme sadece kartla, TEST KARTI simülasyonuyla yapılır; kart bilgisi saklanmaz.
# Kabul edilen test kartları (gerçek bankaya gitmez):
TEST_CARDS = {"4242424242424242", "5555555555554444"}


def card_ok(number: str, expiry: str, cvv: str) -> str | None:
    """Test kartını kontrol eder. Sorun yoksa None, varsa kullanıcıya gösterilecek mesaj döner.
    Kart numarası, SKT ve CVV hiçbir yere yazılmaz (veritabanı, dosya, log): bu fonksiyon bitince unutulur."""
    digits = re.sub(r"\D", "", number)
    if digits not in TEST_CARDS:
        return "Kart reddedildi. Bu bir simülasyon: test kartı 4242 4242 4242 4242 kullan."
    m = re.fullmatch(r"\s*(\d{2})\s*/\s*(\d{2})\s*", expiry)
    if not m or not 1 <= int(m.group(1)) <= 12:
        return "Son kullanma tarihi AA/YY biçiminde olmalı (örn. 12/28)."
    if (2000 + int(m.group(2)), int(m.group(1))) < (today().year, today().month):
        return "Kartın son kullanma tarihi geçmiş."
    if not re.fullmatch(r"\d{3}", cvv.strip()):
        return "CVV 3 haneli olmalı."
    return None


@router.post("/kort-ayir")
def book(request: Request, kort: int = Form(...), gun: str = Form(...), saat: int = Form(...),
         sure: int = Form(...), k1: str = Form(""), k2: str = Form(""), k3: str = Form(""),
         kart_no: str = Form(""), kart_skt: str = Form(""), kart_cvv: str = Form(""),
         user=Depends(current_customer)):
    back = RedirectResponse(f"/kort-ayir?kort={kort}&gun={gun}", status_code=303)
    problem = card_ok(kart_no, kart_skt, kart_cvv)
    if problem:
        flash(request, "err", problem)
        return back
    try:
        # 1) Katılımcı e-postalarını müşteri ID'lerine çevir
        ids = []
        for email in (k1, k2, k3):
            if not email.strip():
                continue
            out, _ = call("app", "sp_find_customer_by_email", [email, None, None])
            if out[1] is None:
                flash(request, "err", f"{email} e-postası ile kayıtlı üye bulunamadı.")
                return back
            if out[1] == user["id"]:
                flash(request, "err", "Kendini katılımcı olarak ekleyemezsin.")
                return back
            ids.append(str(out[1]))

        # 2) Tek çağrı: rezervasyon + katılımcılar + fatura + ödeme (tek transaction)
        start = f"{gun} {saat:02d}:00:00"
        out, _ = call("app", "sp_book_and_pay",
                      [user["id"], kort, start, sure, ",".join(ids), "Online", "Card", None, None, None])
    except mysql.connector.Error as e:
        # örn. "Bu kort seçilen saatte dolu (BR-01)." ya da "Kortlar 08:00 - 23:00 arası açık."
        flash(request, "err", to_message(e))
        return back

    res_id, invoice = out[8], out[9]
    flash(request, "ok", f"Rezervasyon #{res_id} oluşturuldu. Fatura: {invoice}")
    return RedirectResponse("/rezervasyonlarim", status_code=303)


@router.get("/rezervasyonlarim")
def my_reservations(request: Request, durum: str = "", user=Depends(current_customer)):
    _, sets = call("app", "sp_my_reservations", [user["id"]])
    rows = sets[0] if sets else []
    current = now()
    for r in rows:
        # Buton görünümü için; asıl 24 saat kuralını trigger uygular (BR-05)
        r["can_cancel"] = r["Is_Owner"] and r["Status"] == "Upcoming" and r["Start_Time"] - current >= timedelta(hours=24)
    if durum == "yaklasan":
        rows = [r for r in rows if r["Status"] == "Upcoming"]
    elif durum == "gecmis":
        rows = [r for r in rows if r["Status"] != "Upcoming"]
    return render(request, "rezervasyonlarim.html", rows=rows, durum=durum)


@router.post("/rezervasyonlarim/{res_id}/iptal")
def cancel(request: Request, res_id: int, user=Depends(current_customer)):
    try:
        call("app", "sp_cancel_reservation", [res_id, "Customer Request", user["id"], None])
        flash(request, "ok", f"#{res_id} iptal edildi. Ödemen iade için muhasebeye iletildi.")
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))
    return RedirectResponse("/rezervasyonlarim", status_code=303)


@router.get("/fatura/{res_id}")
def invoice(request: Request, res_id: int, user=Depends(current_customer)):
    try:
        _, sets = call("app", "sp_my_invoice", [user["id"], res_id])
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))
        return RedirectResponse("/rezervasyonlarim", status_code=303)
    inv = sets[0][0] if sets and sets[0] else None
    if not inv:
        flash(request, "err", "Bu rezervasyonun faturası yok.")
        return RedirectResponse("/rezervasyonlarim", status_code=303)
    return render(request, "fatura.html", inv=inv)


def load_profile(user_id: int) -> dict:
    _, sets = call("app", "sp_get_customer_profile", [user_id])
    return sets[0][0]


@router.get("/profil")
def profile_page(request: Request, user=Depends(current_customer)):
    return render(request, "profil.html", p=load_profile(user["id"]))


@router.post("/profil")
def profile_save(request: Request, ad: str = Form(...), soyad: str = Form(...), email: str = Form(...),
                 telefon: str = Form(...), user=Depends(current_customer)):
    try:
        call("app", "sp_update_customer", [user["id"], ad, soyad, email, telefon])
        request.session["user"] = {**user, "name": f"{ad} {soyad}"}
        flash(request, "ok", "Bilgilerin güncellendi.")
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))      # 1062: aynı e-posta/telefon
    return RedirectResponse("/profil", status_code=303)


@router.post("/profil/pasif")
def profile_deactivate(request: Request, user=Depends(current_customer)):
    try:
        call("app", "sp_deactivate_customer", [user["id"]])
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))      # BR-16: ileri tarihli rezervasyon varsa
        return RedirectResponse("/profil", status_code=303)
    request.session.clear()
    flash(request, "ok", "Hesabın pasif yapıldı. Geçmiş faturaların yasal olarak saklanıyor.")
    return RedirectResponse("/", status_code=303)
