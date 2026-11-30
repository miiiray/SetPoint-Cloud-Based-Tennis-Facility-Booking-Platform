-- =========================================
-- SetPoint - 03_business_queries.sql
-- Rapor sorguları: tesis müdürünün soruları ve cevapları.
-- Hiçbir sorgu veri değiştirmez (sadece SELECT).
-- Kurulumdan (01 -> 02 -> 02b) sonra çalıştırılır. 7 sorgu: çoklu JOIN, GROUP BY/HAVING,
-- RANK(), LAG(), SUM() OVER + PARTITION BY, CTE (WITH), HOUR() gruplama.
-- =========================================
USE setpoint;

-- Q1) Önümüzdeki rezervasyonlar: kim, hangi kort, kaç kişi, ne kadar, ödendi mi?
-- Teknik: çoklu JOIN (5 kaynak), LEFT JOIN
SELECT
  s.Reservation_ID                             AS Rez_No,
  DATE_FORMAT(s.Start_Time, '%d.%m.%Y %H:%i') AS Baslangic,
  s.Duration_Hours                             AS Saat,
  co.Court_Name                                AS Kort,
  CONCAT(cu.First_Name, ' ', cu.Last_Name)     AS Rezervasyonu_Yapan,
  s.Player_Count                               AS Kisi,
  t.Invoice_Number                             AS Fatura,
  t.Grand_Total                                AS Tutar,
  ps.Payment_Status                            AS Odeme
FROM v_reservation_status s
JOIN Customers cu            ON cu.Customer_ID   = s.Customer_ID
JOIN Courts co               ON co.Court_ID      = s.Court_ID
LEFT JOIN v_invoice_totals t ON t.Reservation_ID = s.Reservation_ID
LEFT JOIN v_payment_status ps ON ps.Invoice_Number = t.Invoice_Number
WHERE s.Status = 'Upcoming'
ORDER BY s.Start_Time;

-- Q2) Hangi kort ne kadar kazandırıyor? (En az 3 ödenmiş rezervasyonu olan kortlar)
-- Teknik: GROUP BY + HAVING (iade edilenler gelir sayılmaz)
SELECT
  co.Court_Name          AS Kort,
  COUNT(*)               AS Odenen_Rezervasyon,
  SUM(s.Duration_Hours)  AS Toplam_Saat,
  SUM(ps.Amount)         AS Gelir
FROM v_payment_status ps
JOIN v_reservation_status s ON s.Reservation_ID = ps.Reservation_ID
JOIN Courts co              ON co.Court_ID      = s.Court_ID
WHERE ps.Payment_Status = 'Paid'
GROUP BY co.Court_ID, co.Court_Name
HAVING COUNT(*) >= 3
ORDER BY Gelir DESC;

-- Q3) En çok harcayan müşteriler kim? (İlk 3 sıra, eşit harcayanlar dahil; iadeler hariç)
-- Teknik: GROUP BY + RANK() OVER (window function) + alt sorgu
SELECT Sira, Musteri, Rezervasyon, Toplam_Harcama
FROM (
  SELECT
    RANK() OVER (ORDER BY SUM(ps.Amount) DESC)  AS Sira,
    CONCAT(cu.First_Name, ' ', cu.Last_Name)    AS Musteri,
    COUNT(*)                                    AS Rezervasyon,
    SUM(ps.Amount)                              AS Toplam_Harcama
  FROM v_payment_status ps
  JOIN Reservations r ON r.Reservation_ID = ps.Reservation_ID
  JOIN Customers cu   ON cu.Customer_ID   = r.Customer_ID
  WHERE ps.Payment_Status = 'Paid'
  GROUP BY cu.Customer_ID, cu.First_Name, cu.Last_Name
) AS siralama
WHERE Sira <= 3
ORDER BY Sira, Musteri;

-- Q4) Aylık net gelir bir önceki aya göre yüzde kaç değişti?
-- Teknik: LAG() OVER (window function), adlandırılmış pencere (WINDOW)
SELECT
  Month                                   AS Ay,
  Net_Collected                           AS Net_Gelir,
  LAG(Net_Collected) OVER w               AS Onceki_Ay,
  ROUND((Net_Collected - LAG(Net_Collected) OVER w)
        / LAG(Net_Collected) OVER w * 100, 1) AS Degisim_Yuzde
FROM v_finance_monthly
WINDOW w AS (ORDER BY Month)
ORDER BY Month;

-- Q5) Gün gün kasaya giren net para nasıl birikti? (Toplam ve ay içinde)
-- Teknik: SUM() OVER (kümülatif toplam), PARTITION BY
SELECT
  Event_Date                                   AS Gun,
  Net_Collected                                AS Gunluk_Net,
  SUM(Net_Collected) OVER (ORDER BY Event_Date) AS Toplam_Birikim,
  SUM(Net_Collected) OVER (PARTITION BY DATE_FORMAT(Event_Date, '%Y-%m')
                           ORDER BY Event_Date) AS Ay_Ici_Birikim
FROM v_finance_daily
ORDER BY Event_Date;

-- Q6) Hangi müşteriler rezervasyon yapıp gelmiyor? (No-show oranı)
-- Teknik: CTE (WITH), koşullu toplam
WITH gecmis AS (            -- 1. adım: sadece sonucu belli olan geçmiş rezervasyonlar
  SELECT Customer_ID, Status
  FROM v_reservation_status
  WHERE Status IN ('Completed', 'No_Show')
),
ozet AS (                   -- 2. adım: müşteri başına sayılar
  SELECT Customer_ID,
         COUNT(*)                AS Gecmis_Rezervasyon,
         SUM(Status = 'No_Show') AS Gelmedigi
  FROM gecmis
  GROUP BY Customer_ID
)
SELECT                      -- 3. adım: isim ve oran
  CONCAT(cu.First_Name, ' ', cu.Last_Name)               AS Musteri,
  o.Gecmis_Rezervasyon,
  o.Gelmedigi,
  ROUND(o.Gelmedigi / o.Gecmis_Rezervasyon * 100)        AS NoShow_Yuzde
FROM ozet o
JOIN Customers cu ON cu.Customer_ID = o.Customer_ID
WHERE o.Gelmedigi > 0
ORDER BY NoShow_Yuzde DESC, o.Gelmedigi DESC;

-- Q7) Kortlar en çok hangi saatlerde dolu? (İptaller hariç, başlangıç saatine göre)
-- Teknik: GROUP BY + fonksiyon (HOUR)
SELECT
  CONCAT(LPAD(HOUR(Start_Time), 2, '0'), ':00') AS Saat,
  COUNT(*)                                      AS Rezervasyon,
  SUM(Player_Count)                             AS Oyuncu
FROM v_reservation_status
WHERE Status <> 'Cancelled'
GROUP BY Saat
ORDER BY Rezervasyon DESC, Saat;
