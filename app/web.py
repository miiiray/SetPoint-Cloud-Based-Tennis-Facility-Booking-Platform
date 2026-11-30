"""
web.py - Bütün sayfaların ortak kullandığı küçük yardımcılar:
  * şablon motoru (Jinja2) ve filtreler (para, tarih)
  * flash mesajları (işlem sonrası yeşil/kırmızı kutu)
  * giriş kontrolü: kim hangi sayfaya girebilir
"""
from datetime import date, datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from fastapi import Request
from fastapi.templating import Jinja2Templates

from .db import call, money

BASE = Path(__file__).resolve().parent
templates = Jinja2Templates(directory=str(BASE / "templates"))

AYLAR = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
GUNLER = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]


def tarih(v, saat=True):
    """datetime -> '15 Ara 2026 18:00'"""
    if v is None:
        return "-"
    if isinstance(v, str):
        v = datetime.fromisoformat(v)
    s = f"{v.day:02d} {AYLAR[v.month - 1]} {v.year}"
    if saat and isinstance(v, datetime):
        s += f" {v:%H:%M}"
    return s


def kort_rengi(name: str) -> str:
    """Kort türü ER'da ayrı kolon değil, adın içinde ('Kort 1 - Toprak')."""
    n = (name or "").lower()
    if "toprak" in n:
        return "#C8643B"
    if "çim" in n or "cim" in n:
        return "#5E8F3E"
    if "kapalı" in n or "kapali" in n:
        return "#2E7D7A"
    return "#1F5FA8"


DURUM = {  # view'lardaki İngilizce durum -> ekrandaki etiket ve renk sınıfı
    "Upcoming": ("Yaklaşan", "t-up"), "Completed": ("Tamamlandı", "t-ok"),
    "Cancelled": ("İptal", "t-x"), "No_Show": ("Gelmedi", "t-ns"),
    "Paid": ("Ödendi", "t-ok"), "Refunded": ("İade edildi", "t-r"),
    "Active": ("Açık", "t-ok"), "Closed": ("Kapalı", "t-x"),
}

templates.env.filters["tl"] = money
templates.env.filters["tarih"] = tarih
templates.env.filters["gun"] = lambda v: tarih(v, saat=False)
templates.env.filters["saat"] = lambda v: f"{v:%H:%M}" if v else "-"
templates.env.filters["kort_rengi"] = kort_rengi
templates.env.globals["DURUM"] = DURUM


# ---------- flash mesajları ----------
def flash(request: Request, kind: str, text: str):
    """kind: 'ok' (yeşil) ya da 'err' (kırmızı). Bir sonraki sayfada bir kez gösterilir."""
    request.session["flash"] = request.session.get("flash", []) + [{"kind": kind, "text": text}]


def render(request: Request, name: str, **ctx):
    ctx.setdefault("user", request.session.get("user"))
    ctx["flashes"] = request.session.pop("flash", [])
    return templates.TemplateResponse(request, name, ctx)


# ---------- giriş kontrolü ----------
class NeedLogin(Exception):
    """Giriş yapılmamışsa ya da rol uymuyorsa fırlatılır; main.py giriş sayfasına yönlendirir."""
    def __init__(self, next_url: str = "/"):
        self.next_url = next_url


def current_customer(request: Request) -> dict:
    """Giriş yapmış ve hesabı hâlâ aktif olan müşteri (pasif yapılan ya da
    anonimleştirilen hesabın oturumu hemen kapanır)."""
    u = request.session.get("user")
    if not u or u["kind"] != "customer":
        raise NeedLogin(str(request.url.path))
    _, sets = call("app", "sp_get_customer_profile", [u["id"]])
    if not sets or not sets[0] or not sets[0][0]["Is_Active"]:
        request.session.clear()
        raise NeedLogin(str(request.url.path))
    return u


def staff_of(role: str):
    """Sadece belirli roldeki, hâlâ AKTİF personelin girebileceği sayfalar için.
    BR-15: sadece aktif personel giriş yapabilir ve işlem yapabilir. Manager bir personeli
    pasif yaparsa ya da rolünü değiştirirse, o kişinin açık oturumu bir sonraki tıklamada kapanır."""
    def dep(request: Request) -> dict:
        u = request.session.get("user")
        if not u or u["kind"] != "staff" or u["role"] != role:
            raise NeedLogin(str(request.url.path))
        _, sets = call("app", "sp_get_staff_login", [u["email"]])
        row = sets[0][0] if sets and sets[0] else None
        if not row or not row["Is_Active"] or row["Role"] != role or row["Staff_ID"] != u["id"]:
            request.session.clear()
            raise NeedLogin(str(request.url.path))
        return u
    return dep


TZ = ZoneInfo("Europe/Istanbul")   # BR-18


def now() -> datetime:
    """Şu an, Europe/Istanbul saatiyle (veritabanındaki DATETIME'larla karşılaştırmak için saat dilimsiz)."""
    return datetime.now(TZ).replace(tzinfo=None)


def today() -> date:
    return now().date()
