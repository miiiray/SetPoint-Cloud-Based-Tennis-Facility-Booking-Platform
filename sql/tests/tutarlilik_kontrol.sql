-- =========================================
-- SetPoint - Tutarlılık kontrol sorguları
-- Her sorgunun beklenen sonucu yorumda yazıyor.
-- "0" beklenen sorgular bir sorun olursa sorunlu satırları sayar.
-- =========================================
USE setpoint;

-- K1) Faturası olmayan rezervasyon (beklenen: 0)
SELECT COUNT(*) AS faturasiz_rezervasyon
FROM Reservations r
LEFT JOIN Invoices i ON i.Reservation_ID = r.Reservation_ID
WHERE i.Invoice_ID IS NULL;

-- K2) Ödemesi olmayan fatura (beklenen: 0)
SELECT COUNT(*) AS odemesiz_fatura
FROM Invoices i
LEFT JOIN Payments p ON p.Invoice_ID = i.Invoice_ID
WHERE p.Payment_ID IS NULL;

-- K3) Fatura numarasında boşluk (beklenen: üç sayı da aynı, 24 | 24 | 24)
SELECT COUNT(*) AS fatura_sayisi,
       MAX(CAST(SUBSTRING(Invoice_Number, 5) AS UNSIGNED)) AS en_buyuk_numara,
       (SELECT Last_Number FROM Document_Sequences WHERE Seq_Name = 'INVOICE') AS sayac
FROM Invoices;

-- K4) Aynı kortta çakışan aktif rezervasyon (beklenen: 0)
SELECT COUNT(*) AS kort_cakismasi
FROM Reservations a
JOIN Reservations b
  ON a.Court_ID = b.Court_ID
 AND a.Reservation_ID < b.Reservation_ID
 AND a.Start_Time < b.End_Time
 AND b.Start_Time < a.End_Time
WHERE a.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
  AND b.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations);

-- K5) Aynı kişinin aynı saatte iki aktif rezervasyonu (beklenen: 0)
WITH kisiler AS (
  SELECT r.Reservation_ID, r.Customer_ID, r.Start_Time, r.End_Time
  FROM Reservations r
  UNION ALL
  SELECT r.Reservation_ID, p.Customer_ID, r.Start_Time, r.End_Time
  FROM Reservation_Participants p
  JOIN Reservations r ON r.Reservation_ID = p.Reservation_ID
), aktif AS (
  SELECT * FROM kisiler
  WHERE Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
)
SELECT COUNT(*) AS kisi_cakismasi
FROM aktif a
JOIN aktif b
  ON a.Customer_ID = b.Customer_ID
 AND a.Reservation_ID < b.Reservation_ID
 AND a.Start_Time < b.End_Time
 AND b.Start_Time < a.End_Time;

-- K6) Aktif bakım bloğuyla çakışan aktif rezervasyon (beklenen: 0)
SELECT COUNT(*) AS bakim_cakismasi
FROM Reservations r
JOIN Maintenance_Blocks m
  ON m.Court_ID = r.Court_ID
 AND m.Archived_At IS NULL
 AND m.Start_Time < r.End_Time
 AND r.Start_Time < m.End_Time
WHERE r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations);

-- K7) 3'ten fazla katılımcısı olan rezervasyon (beklenen: 0)
SELECT COUNT(*) AS fazla_katilimci
FROM (SELECT Reservation_ID FROM Reservation_Participants
      GROUP BY Reservation_ID HAVING COUNT(*) > 3) x;

-- K8) Kendini katılımcı olarak eklemiş rezervasyon sahibi (beklenen: 0)
SELECT COUNT(*) AS kendini_eklemis
FROM Reservation_Participants p
JOIN Reservations r ON r.Reservation_ID = p.Reservation_ID
WHERE p.Customer_ID = r.Customer_ID;

-- K9) İptal edilmemiş rezervasyonun iadesi (beklenen: 0)
SELECT COUNT(*) AS iptalsiz_iade
FROM Refunds f
JOIN Payments p ON p.Payment_ID = f.Payment_ID
JOIN Invoices i ON i.Invoice_ID = p.Invoice_ID
LEFT JOIN Cancellations c ON c.Reservation_ID = i.Reservation_ID
WHERE c.Cancellation_ID IS NULL;

-- K10) İadeyi Accounting dışında biri onaylamış (beklenen: 0)
SELECT COUNT(*) AS yanlis_rol_iade
FROM Refunds f
JOIN Staff s ON s.Staff_ID = f.Refunded_By
WHERE s.Role <> 'Accounting';
