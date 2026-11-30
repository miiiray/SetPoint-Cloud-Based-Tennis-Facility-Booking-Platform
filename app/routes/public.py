"""
public.py - Giriş yapmadan açılan sayfalar. MySQL hesabı: sp_app (role_app)

  GET  /         ana sayfa (kortlar Courts tablosundan canlı)
  GET  /giris    giriş formu         POST /giris   -> sp_get_customer_login / sp_get_staff_login
  GET  /uye-ol   üye olma formu      POST /uye-ol  -> sp_register_customer
  GET  /cikis    oturumu kapat
"""
import bcrypt
import mysql.connector
from fastapi import APIRouter, Form, Request
from fastapi.responses import RedirectResponse

from ..db import call, query
from ..errors import to_message
from ..web import flash, render

router = APIRouter()

PANEL = {"Reception": "/resepsiyon", "Accounting": "/muhasebe", "Manager": "/yonetim"}


def check_password(plain: str, stored: str | None) -> bool:
    """bcrypt karşılaştırması. Veritabanındaki hash bcrypt değilse (örn. anonimleştirilmiş
    müşteri '****') hiçbir şifre eşleşmez."""
    if not stored:
        return False
    try:
        return bcrypt.checkpw(plain.encode(), stored.strip().encode())
    except ValueError:
        return False


@router.get("/")
def home(request: Request):
    courts = query("app", "SELECT Court_ID, Court_Name, Price_Per_Person_Hour, Status "
                          "FROM Courts ORDER BY Court_ID")
    return render(request, "index.html", courts=courts)


@router.get("/giris")
def login_page(request: Request, next: str = "", tur: str = "musteri"):
    return render(request, "giris.html", next=next, tur=tur)


@router.post("/giris")
def login(request: Request, tur: str = Form("musteri"), email: str = Form(...),
          sifre: str = Form(...), next: str = Form("")):
    try:
        if tur == "personel":
            _, sets = call("app", "sp_get_staff_login", [email])
        else:
            _, sets = call("app", "sp_get_customer_login", [email])
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))
        return RedirectResponse(f"/giris?tur={tur}", status_code=303)

    row = sets[0][0] if sets and sets[0] else None
    if not row or not check_password(sifre, row["Password_Hash"]):
        flash(request, "err", "E-posta ya da şifre hatalı.")
        return RedirectResponse(f"/giris?tur={tur}&next={next}", status_code=303)
    if not row["Is_Active"]:
        flash(request, "err", "Bu hesap pasif durumda.")
        return RedirectResponse(f"/giris?tur={tur}", status_code=303)

    name = f'{row["First_Name"]} {row["Last_Name"]}'
    if tur == "personel":
        request.session["user"] = {"kind": "staff", "id": row["Staff_ID"], "name": name, "role": row["Role"],
                                   "email": email.strip().lower()}
        return RedirectResponse(PANEL[row["Role"]], status_code=303)

    request.session["user"] = {"kind": "customer", "id": row["Customer_ID"], "name": name}
    flash(request, "ok", f'Hoş geldin {row["First_Name"]}!')
    return RedirectResponse(next if next.startswith("/") else "/kort-ayir", status_code=303)


@router.get("/cikis")
def logout(request: Request):
    request.session.clear()
    return RedirectResponse("/", status_code=303)


@router.get("/uye-ol")
def register_page(request: Request):
    return render(request, "uye_ol.html", form={}, error="")


@router.post("/uye-ol")
def register(request: Request, ad: str = Form(...), soyad: str = Form(...), email: str = Form(...),
             telefon: str = Form(...), dogum: str = Form(...), sifre: str = Form(...),
             sifre2: str = Form(...), kvkk: str = Form(None)):
    form = {"ad": ad, "soyad": soyad, "email": email, "telefon": telefon, "dogum": dogum}

    # Bunlar iş kuralı değil, form kontrolü: veritabanına hiç gitmeden yakalanır
    if sifre != sifre2:
        return render(request, "uye_ol.html", form=form, error="Şifreler aynı değil.")
    if len(sifre) < 8:
        return render(request, "uye_ol.html", form=form, error="Şifre en az 8 karakter olmalı.")
    if not kvkk:
        return render(request, "uye_ol.html", form=form, error="KVKK metnini onaylamalısın.")

    # Şifre veritabanına düz yazı olarak gitmez: bcrypt ile hash'lenir (60 karakter, CHAR(60))
    hashed = bcrypt.hashpw(sifre.encode(), bcrypt.gensalt()).decode()
    try:
        out, _ = call("app", "sp_register_customer", [ad, soyad, email, telefon, dogum, hashed, None])
    except mysql.connector.Error as e:
        # 1062 (aynı e-posta/telefon), 1644 (16 yaş, BR-04), 3819 (telefon formatı)
        return render(request, "uye_ol.html", form=form, error=to_message(e))

    request.session["user"] = {"kind": "customer", "id": out[6], "name": f"{ad} {soyad}"}
    flash(request, "ok", "Üyeliğin oluşturuldu. Şimdi kortunu seçebilirsin.")
    return RedirectResponse("/kort-ayir", status_code=303)
