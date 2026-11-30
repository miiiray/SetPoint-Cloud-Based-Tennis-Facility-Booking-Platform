"""
main.py - Uygulamanın giriş noktası.
Çalıştırma:  uvicorn app.main:app --reload
Tarayıcı:    http://127.0.0.1:8000

Burada sadece uygulama kurulur; sayfalar routes/ klasöründe, rollere göre ayrı dosyalarda:
  public.py     -> ana sayfa, giriş, üye ol, çıkış          (MySQL: sp_app)
  customer.py   -> kort ayır, rezervasyonlarım, fatura, profil (MySQL: sp_app)
  reception.py  -> bugün + check-in, masada rezervasyon     (MySQL: sp_elif)
  accounting.py -> iadeler + ödemeler, finans raporu         (MySQL: sp_zehra)
  manager.py    -> panel, kortlar, bakım, personel, müşteriler (MySQL: sp_selin)
"""
import os
from pathlib import Path

import mysql.connector
from fastapi import FastAPI, Request
from fastapi.responses import RedirectResponse
from fastapi.staticfiles import StaticFiles
from starlette.middleware.sessions import SessionMiddleware

from .errors import to_message
from .routes import accounting, customer, manager, public, reception
from .web import NeedLogin, flash, render

app = FastAPI(title="SetPoint")

# Oturum: giriş yapan kişinin bilgisi imzalı bir çerezde tutulur
app.add_middleware(SessionMiddleware, secret_key=os.getenv("SECRET_KEY", "dev-secret-degistir"))

app.mount("/static", StaticFiles(directory=str(Path(__file__).parent / "static")), name="static")

for module in (public, customer, reception, accounting, manager):
    app.include_router(module.router)


@app.exception_handler(NeedLogin)
async def need_login(request: Request, exc: NeedLogin):
    """Giriş yapmadan korumalı bir sayfaya gelinirse giriş sayfasına gönder."""
    flash(request, "err", "Bu sayfa için giriş yapmalısın.")
    return RedirectResponse(f"/giris?next={exc.next_url}", status_code=303)


@app.exception_handler(mysql.connector.Error)
async def db_error(request: Request, exc: mysql.connector.Error):
    """Bir sayfa açılırken (okuma sırasında) MySQL hatası olursa uygulama çökmez,
    sade bir hata sayfası gösterilir."""
    return render(request, "hata.html", message=to_message(exc), code=exc.errno)
