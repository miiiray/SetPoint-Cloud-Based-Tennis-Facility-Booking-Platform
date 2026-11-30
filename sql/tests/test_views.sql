-- =========================================
-- SetPoint - View testleri (test_views.sql)
-- Ön koşul: 01 -> 02 -> 02b çalıştırılmış olmalı.
-- Bu dosyadaki sorgular sadece OKUR; hepsini birden çalıştırabilirsiniz.
-- Beklenen değerler 30 Kasım - 15 Aralık 2026 arasında geçerlidir (durumlar NOW()'a göre hesaplanır).
-- =========================================
USE setpoint;

-- V1) A1: 64 satır. Durum sayıları: Completed 45, No_Show 6, Cancelled 9, Upcoming 4
--     No_Show: R4, R12, R18, R37, R47, R52
--     Cancelled: R6, R15, R19, R21, R26, R48, R55, R58, R60
--     Upcoming: R61, R62, R63, R64
SELECT Reservation_ID, Duration_Hours, Player_Count, Status
FROM v_reservation_status;
SELECT Status, COUNT(*) AS Adet FROM v_reservation_status GROUP BY Status;

-- V2) A2: R53 = 4 kişi, 2 saat, 3200.00 / 2666.67 / 533.33; R41 = 2100.00 (Kort 1'in eski fiyatı 350)
SELECT Invoice_Number, Player_Count, Duration_Hours, Grand_Total, Net_Amount, Tax_Amount
FROM v_invoice_totals;

-- V3) A3: 64 satır; 7 ödeme 'Refunded' (6, 15, 19, 21, 26, 48, 55)
SELECT * FROM v_payment_status;
SELECT Payment_Status, COUNT(*) AS Adet FROM v_payment_status GROUP BY Payment_Status;

-- V4) A4: 2 satır; R58 Mert Çelik 900.00 ve R60 Zeynep Ak 400.00
SELECT * FROM v_pending_refunds;

-- V5) A5: 32 satır; de***@mail.com, +90555****0001, ANON17
SELECT * FROM v_customers_masked;

-- V6) A6: 5 satır: R61-R64 ve 17 Aralık Kort 3 bakımı; R58 ve R60 yok (iptal)
SELECT * FROM v_court_schedule ORDER BY Start_Time;

-- V7) A9: aylık rapor (Toplanan / İade / Net / Net KDV)
--   2026-03 12600.00 / 0.00    / 12600.00 / 2100.00
--   2026-04  8600.00 / 1050.00 /  7550.00 / 1258.34
--   2026-05 10850.00 / 1400.00 /  9450.00 / 1575.00
--   2026-06  9600.00 / 1500.00 /  8100.00 / 1350.00
--   2026-07  6700.00 / 2100.00 /  4600.00 /  766.67
--   2026-08  6600.00 / 0.00    /  6600.00 / 1099.99
--   2026-09  7000.00 / 0.00    /  7000.00 / 1166.66
--   2026-10  6750.00 / 1800.00 /  4950.00 /  824.99
--   2026-11 16350.00 / 1800.00 / 14550.00 / 2424.99
SELECT * FROM v_finance_monthly ORDER BY Month;

-- V8) A8: günlük rapor
SELECT * FROM v_finance_daily ORDER BY Event_Date;

-- V9) Yıllık rapor: 2026 | 85050.00 | 9650.00 | 75400.00 | 12566.64
SELECT LEFT(Month, 4) AS Year, SUM(Collected), SUM(Refunded), SUM(Net_Collected), SUM(Net_Tax)
FROM v_finance_monthly GROUP BY LEFT(Month, 4);

-- V10) A10: 6 bakım bloğu (1'i arşivlenmiş), sebep ve oluşturan adıyla
SELECT * FROM v_maintenance_list ORDER BY Start_Time;

-- V11) A11: 64 satır; check-in'i olan 45 rezervasyon (hepsi Completed olanlar)
SELECT COUNT(*) AS Toplam, SUM(Checked_In_At IS NOT NULL) AS CheckIn_Olan FROM v_checkin_status;

-- V12) A12: 6 personel; şifre hash'i sütunu YOK
SELECT * FROM v_staff_list;
