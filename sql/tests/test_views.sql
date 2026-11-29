-- =========================================
-- SetPoint - View testleri (test_views.sql)
-- Ön koşul: 01 -> 02 -> 03 çalıştırılmış olmalı.
-- Bu dosyadaki sorgular sadece OKUR; hepsini birden çalıştırabilirsiniz.
-- =========================================
USE setpoint;

-- V1) A1: 24 satır. R7, R12 = No_Show; R8, R15, R18, R20 = Cancelled; R21-R24 = Upcoming
SELECT Reservation_ID, Duration_Hours, Player_Count, Status
FROM v_reservation_status;

-- V2) A2: R13 = 4 kişi, 2 saat, 3200.00 / 2666.67 / 533.33; R1 = 2100.00 (Kort 1'in eski fiyatı)
SELECT Invoice_Number, Player_Count, Duration_Hours, Grand_Total, Net_Amount, Tax_Amount
FROM v_invoice_totals;

-- V3) A3: 24 satır; 8 ve 15 numaralı ödemeler 'Refunded'
SELECT * FROM v_payment_status;

-- V4) A4: 2 satır; R18 Mert Çelik 900.00 ve R20 Zeynep Ak 400.00
SELECT * FROM v_pending_refunds;

-- V5) A5: 17 satır; de***@mail.com, +90555****0001, ANON17
SELECT * FROM v_customers_masked;

-- V6) A6: R21-R24 ve 17 Aralık Kort 3 bakımı; R18 ve R20 yok (iptal)
SELECT * FROM v_court_schedule ORDER BY Start_Time;

-- V7) A9: Eylül 7000/0/7000/1166.66, Ekim 6750/1800/4950/824.99, Kasım 16350/1800/14550/2424.99
SELECT * FROM v_finance_monthly ORDER BY Month;

-- V8) A8: günlük rapor
SELECT * FROM v_finance_daily ORDER BY Event_Date;

-- V9) Yıllık rapor: 2026 | 30100.00 | 3600.00 | 26500.00 | 4416.64
SELECT LEFT(Month, 4) AS Year, SUM(Collected), SUM(Refunded), SUM(Net_Collected), SUM(Net_Tax)
FROM v_finance_monthly GROUP BY LEFT(Month, 4);
