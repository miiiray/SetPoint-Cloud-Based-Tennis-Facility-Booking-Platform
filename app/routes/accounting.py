"""
accounting.py - Muhasebe paneli. MySQL hesabı: sp_zehra (role_accounting)

  GET  /muhasebe                 v_pending_refunds + v_payment_status (ödeme listesi)
  POST /muhasebe/iade/{pay_id}   sp_refund (BR-11)
  GET  /muhasebe/faturalar       v_invoice_totals + v_payment_status (BR-14: faturaları görür)
  GET  /muhasebe/finans          günlük / aylık / yıllık rapor: v_finance_daily, v_finance_monthly (BR-19)
  GET  /muhasebe/finans.csv      aynı veri, Excel'de açılabilir CSV

Finans raporu Manager panelinde de açılır (BR-19: "Accounting ve Manager ... görür");
o yüzden rapor verisini hazırlayan finance_data() fonksiyonu rol adını parametre alır.
"""
import csv
import io

import mysql.connector
from fastapi import APIRouter, Depends, Request
from fastapi.responses import RedirectResponse, StreamingResponse

from ..db import call, query
from ..errors import to_message
from ..web import flash, render, staff_of, today

router = APIRouter(prefix="/muhasebe")
ROLE = "Accounting"
me = staff_of(ROLE)


@router.get("")
def refunds_page(request: Request, user=Depends(me)):
    pending = query(ROLE, "SELECT * FROM v_pending_refunds ORDER BY Cancelled_At")
    payments = query(ROLE, """
        SELECT ps.Payment_ID, ps.Invoice_Number, ps.Reservation_ID, ps.Payment_Channel,
               ps.Payment_Method, ps.Paid_At, ps.Amount, ps.Payment_Status,
               co.Court_Name, CONCAT(c.First_Name, ' ', c.Last_Name) AS Customer_Name
        FROM v_payment_status ps
        JOIN v_reservation_status s ON s.Reservation_ID = ps.Reservation_ID
        JOIN Courts co              ON co.Court_ID      = s.Court_ID
        JOIN v_customers_masked c   ON c.Customer_ID    = s.Customer_ID
        ORDER BY ps.Paid_At DESC
        LIMIT 50""")
    month = query(ROLE, "SELECT * FROM v_finance_monthly WHERE Month = %s", (today().strftime("%Y-%m"),))
    kpi = {
        "adet": len(pending),
        "tutar": sum(p["Refund_Amount"] for p in pending),
        "ay_iade": month[0]["Refunded"] if month else 0,
    }
    return render(request, "muhasebe_iade.html", pending=pending, payments=payments, kpi=kpi)


@router.post("/iade/{payment_id}")
def refund(request: Request, payment_id: int, user=Depends(me)):
    try:
        call(ROLE, "sp_refund", [payment_id, user["id"]])
        flash(request, "ok", f"Ödeme #{payment_id} için iade onaylandı.")
    except mysql.connector.Error as e:
        flash(request, "err", to_message(e))      # BR-11: zaten iade edilmiş, iptal edilmemiş...
    return RedirectResponse("/muhasebe", status_code=303)


@router.get("/faturalar")
def invoices_page(request: Request, ay: str = "", user=Depends(me)):
    """Faturalar: tutarlar v_invoice_totals view'ında hesaplanır (BR-10); fatura değiştirilemez (BR-09)."""
    months = query(ROLE, "SELECT DISTINCT DATE_FORMAT(Issued_At, '%Y-%m') AS Ay "
                         "FROM v_invoice_totals ORDER BY Ay DESC")
    ay = ay or (months[0]["Ay"] if months else today().strftime("%Y-%m"))
    rows = query(ROLE, """
        SELECT t.Invoice_Number, t.Reservation_ID, t.Issued_At, co.Court_Name,
               CONCAT(c.First_Name, ' ', c.Last_Name) AS Customer_Name,
               t.Price_Per_Person_Hour, t.Player_Count, t.Duration_Hours,
               t.Net_Amount, t.Tax_Amount, t.Grand_Total, ps.Payment_Status
        FROM v_invoice_totals t
        JOIN v_reservation_status s   ON s.Reservation_ID  = t.Reservation_ID
        JOIN Courts co                ON co.Court_ID       = s.Court_ID
        JOIN v_customers_masked c     ON c.Customer_ID     = s.Customer_ID
        LEFT JOIN v_payment_status ps ON ps.Invoice_Number = t.Invoice_Number
        WHERE DATE_FORMAT(t.Issued_At, '%Y-%m') = %s
        ORDER BY t.Invoice_Number""", (ay,))
    totals = {k: sum(r[k] for r in rows) for k in ("Net_Amount", "Tax_Amount", "Grand_Total")}
    return render(request, "muhasebe_faturalar.html", rows=rows, months=months, ay=ay, totals=totals)


def finance_data(role: str) -> dict:
    """Günlük, aylık ve yıllık rapor (BR-19). Hepsi view'lardan anlık hesaplanır."""
    monthly = query(role, "SELECT * FROM v_finance_monthly ORDER BY Month")
    daily = query(role, "SELECT * FROM v_finance_daily ORDER BY Event_Date DESC LIMIT 31")
    yearly = query(role, """
        SELECT LEFT(Month, 4) AS Year,
               SUM(Collected) AS Collected, SUM(Refunded) AS Refunded,
               SUM(Net_Collected) AS Net_Collected, SUM(Net_Tax) AS Net_Tax
        FROM v_finance_monthly
        GROUP BY LEFT(Month, 4)
        ORDER BY Year""")
    this_month = next((m for m in monthly if m["Month"] == today().strftime("%Y-%m")), None)
    peak = max([float(m["Collected"]) for m in monthly] + [1])
    return dict(monthly=monthly, daily=daily, yearly=yearly, m=this_month, peak=peak)


@router.get("/finans")
def finance_page(request: Request, user=Depends(me)):
    return render(request, "muhasebe_finans.html", active="finans", csv_url="/muhasebe/finans.csv",
                  **finance_data(ROLE))


def finance_csv_response(role: str) -> StreamingResponse:
    daily = query(role, "SELECT * FROM v_finance_daily ORDER BY Event_Date")
    buf = io.StringIO()
    w = csv.writer(buf, delimiter=";")
    w.writerow(["Gün", "Tahsilat", "İade", "Net", "KDV"])
    for d in daily:
        w.writerow([d["Event_Date"], d["Collected"], d["Refunded"], d["Net_Collected"], d["Net_Tax"]])
    return StreamingResponse(iter(["﻿" + buf.getvalue()]), media_type="text/csv",
                             headers={"Content-Disposition": "attachment; filename=setpoint_finans.csv"})


@router.get("/finans.csv")
def finance_csv(request: Request, user=Depends(me)):
    return finance_csv_response(ROLE)
