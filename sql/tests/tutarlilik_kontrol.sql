-- =========================================
-- SetPoint - Tutarlılık kontrolü (tutarlilik_kontrol.sql)
-- Ne zaman: 01 -> 02 -> 02b'den hemen sonra (taze test verisi üzerinde).
-- Sadece OKUR. Tüm dosyayı tek seferde çalıştırın; tek bir tablo çıkar.
-- Her satırda "Sonuc" sütunu GEÇTİ olmalı. KALDI varsa o satırdaki kontrol bozuk demektir.
-- =========================================
USE setpoint;

SELECT Kontrol, Aciklama, Beklenen, Bulunan,
       IF(Beklenen = Bulunan, 'GEÇTİ', 'KALDI') AS Sonuc
FROM (
  -- ---------- Satır sayıları (hocanın istediği 50-100+ satır) ----------
  SELECT 'S1' AS Kontrol, 'Müşteri sayısı' AS Aciklama, 32 AS Beklenen,
         (SELECT COUNT(*) FROM Customers) AS Bulunan
  UNION ALL SELECT 'S2', 'Rezervasyon sayısı', 64, (SELECT COUNT(*) FROM Reservations)
  UNION ALL SELECT 'S3', 'Katılımcı sayısı', 69, (SELECT COUNT(*) FROM Reservation_Participants)
  UNION ALL SELECT 'S4', 'Fatura sayısı', 64, (SELECT COUNT(*) FROM Invoices)
  UNION ALL SELECT 'S5', 'Ödeme sayısı', 64, (SELECT COUNT(*) FROM Payments)
  UNION ALL SELECT 'S6', 'İptal sayısı', 9, (SELECT COUNT(*) FROM Cancellations)
  UNION ALL SELECT 'S7', 'İade sayısı', 7, (SELECT COUNT(*) FROM Refunds)
  UNION ALL SELECT 'S8', 'Bakım bloğu sayısı', 6, (SELECT COUNT(*) FROM Maintenance_Blocks)

  -- ---------- Tutarlılık (hepsi 0 olmalı) ----------
  UNION ALL SELECT 'K1', 'Faturası olmayan rezervasyon (BR-08)', 0,
    (SELECT COUNT(*) FROM Reservations r
     LEFT JOIN Invoices i ON i.Reservation_ID = r.Reservation_ID
     WHERE i.Invoice_ID IS NULL)
  UNION ALL SELECT 'K2', 'Ödemesi olmayan fatura (BR-08)', 0,
    (SELECT COUNT(*) FROM Invoices i
     LEFT JOIN Payments p ON p.Invoice_ID = i.Invoice_ID
     WHERE p.Payment_ID IS NULL)
  UNION ALL SELECT 'K3', 'Fatura numarası boşluğu: sayaç - fatura sayısı (BR-02)', 0,
    (SELECT CAST((SELECT Last_Number FROM Document_Sequences WHERE Seq_Name = 'INVOICE') AS SIGNED) - COUNT(*) FROM Invoices)
  UNION ALL SELECT 'K3b', 'Fatura numarası boşluğu: en büyük numara - fatura sayısı (BR-02)', 0,
    (SELECT MAX(CAST(SUBSTRING(Invoice_Number, 5) AS SIGNED)) - COUNT(*) FROM Invoices)
  UNION ALL SELECT 'K3c', 'Numara sırası tarih sırasıyla uyuşmuyor (yasal sıra, BR-02)', 0,
    (SELECT COUNT(*) FROM Invoices a
     JOIN Invoices b ON a.Invoice_Number < b.Invoice_Number AND a.Issued_At > b.Issued_At)
  UNION ALL SELECT 'K4', 'Aynı kortta çakışan aktif rezervasyon (BR-01)', 0,
    (SELECT COUNT(*) FROM Reservations a
     JOIN Reservations b
       ON a.Court_ID = b.Court_ID AND a.Reservation_ID < b.Reservation_ID
      AND a.Start_Time < b.End_Time AND b.Start_Time < a.End_Time
     WHERE a.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
       AND b.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations))
  UNION ALL SELECT 'K5', 'Aynı kişinin aynı saatte iki aktif rezervasyonu (BR-01)', 0,
    (SELECT COUNT(*)
     FROM (SELECT r.Reservation_ID, r.Customer_ID, r.Start_Time, r.End_Time FROM Reservations r
           UNION ALL
           SELECT r.Reservation_ID, p.Customer_ID, r.Start_Time, r.End_Time
           FROM Reservation_Participants p JOIN Reservations r ON r.Reservation_ID = p.Reservation_ID) a
     JOIN (SELECT r.Reservation_ID, r.Customer_ID, r.Start_Time, r.End_Time FROM Reservations r
           UNION ALL
           SELECT r.Reservation_ID, p.Customer_ID, r.Start_Time, r.End_Time
           FROM Reservation_Participants p JOIN Reservations r ON r.Reservation_ID = p.Reservation_ID) b
       ON a.Customer_ID = b.Customer_ID AND a.Reservation_ID < b.Reservation_ID
      AND a.Start_Time < b.End_Time AND b.Start_Time < a.End_Time
     WHERE a.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
       AND b.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations))
  UNION ALL SELECT 'K6', 'Aktif bakımla çakışan aktif rezervasyon (BR-01, BR-06)', 0,
    (SELECT COUNT(*) FROM Reservations r
     JOIN Maintenance_Blocks m
       ON m.Court_ID = r.Court_ID AND m.Archived_At IS NULL
      AND m.Start_Time < r.End_Time AND r.Start_Time < m.End_Time
     WHERE r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations))
  UNION ALL SELECT 'K7', '3''ten fazla katılımcısı olan rezervasyon (BR-04)', 0,
    (SELECT COUNT(*) FROM (SELECT Reservation_ID FROM Reservation_Participants
                           GROUP BY Reservation_ID HAVING COUNT(*) > 3) x)
  UNION ALL SELECT 'K8', 'Kendini katılımcı olarak eklemiş rezervasyon sahibi (BR-04)', 0,
    (SELECT COUNT(*) FROM Reservation_Participants p
     JOIN Reservations r ON r.Reservation_ID = p.Reservation_ID
     WHERE p.Customer_ID = r.Customer_ID)
  UNION ALL SELECT 'K9', 'İptal edilmemiş rezervasyonun iadesi (BR-11)', 0,
    (SELECT COUNT(*) FROM Refunds f
     JOIN Payments p ON p.Payment_ID = f.Payment_ID
     JOIN Invoices i ON i.Invoice_ID = p.Invoice_ID
     LEFT JOIN Cancellations c ON c.Reservation_ID = i.Reservation_ID
     WHERE c.Cancellation_ID IS NULL)
  UNION ALL SELECT 'K10', 'İadeyi Accounting dışında biri onaylamış (BR-11)', 0,
    (SELECT COUNT(*) FROM Refunds f JOIN Staff s ON s.Staff_ID = f.Refunded_By
     WHERE s.Role <> 'Accounting')
  UNION ALL SELECT 'K11', 'İade, ödemeden ya da iptalden önce (BR-11)', 0,
    (SELECT COUNT(*) FROM Refunds f
     JOIN Payments p      ON p.Payment_ID = f.Payment_ID
     JOIN Invoices i      ON i.Invoice_ID = p.Invoice_ID
     JOIN Cancellations c ON c.Reservation_ID = i.Reservation_ID
     WHERE f.Refunded_At < p.Paid_At OR f.Refunded_At < c.Cancelled_At)
  UNION ALL SELECT 'K12', 'Müşteri iptali son 24 saatte yapılmış (BR-05)', 0,
    (SELECT COUNT(*) FROM Cancellations c JOIN Reservations r ON r.Reservation_ID = c.Reservation_ID
     WHERE c.Cancel_Reason = 'Customer Request' AND c.Cancelled_At > r.Start_Time - INTERVAL 24 HOUR)
  UNION ALL SELECT 'K13', 'Tesis iptalini Manager dışında biri yapmış (BR-05)', 0,
    (SELECT COUNT(*) FROM Cancellations c JOIN Staff s ON s.Staff_ID = c.Cancelled_By
     WHERE s.Role <> 'Manager')
  UNION ALL SELECT 'K14', 'Check-in penceresi dışında check-in (BR-07)', 0,
    (SELECT COUNT(*) FROM Reservations
     WHERE Checked_In_At IS NOT NULL
       AND (Checked_In_At < Start_Time - INTERVAL 15 MINUTE OR Checked_In_At > End_Time))
  UNION ALL SELECT 'K15', 'Check-in''i Reception dışında biri yapmış (BR-07)', 0,
    (SELECT COUNT(*) FROM Reservations r JOIN Staff s ON s.Staff_ID = r.Checked_In_By
     WHERE s.Role <> 'Reception')
  UNION ALL SELECT 'K16', 'İptal edilmiş rezervasyonda check-in (BR-07)', 0,
    (SELECT COUNT(*) FROM Reservations r JOIN Cancellations c ON c.Reservation_ID = r.Reservation_ID
     WHERE r.Checked_In_At IS NOT NULL)
  UNION ALL SELECT 'K17', 'Tesiste ödemeyi Reception dışında biri almış (BR-08)', 0,
    (SELECT COUNT(*) FROM Payments p JOIN Staff s ON s.Staff_ID = p.Received_By
     WHERE p.Payment_Channel = 'Desk' AND s.Role <> 'Reception')
  UNION ALL SELECT 'K18', 'Fatura ve ödeme rezervasyondan önce (BR-02)', 0,
    (SELECT COUNT(*) FROM Reservations r
     JOIN Invoices i ON i.Reservation_ID = r.Reservation_ID
     JOIN Payments p ON p.Invoice_ID = i.Invoice_ID
     WHERE i.Issued_At < r.Created_At OR p.Paid_At < i.Issued_At)
  UNION ALL SELECT 'K19', 'Kayıt olmadan önce rezervasyon yapmış ya da katılmış müşteri (BR-04)', 0,
    (SELECT COUNT(*) FROM (
       SELECT r.Created_At, r.Customer_ID FROM Reservations r
       UNION ALL
       SELECT r.Created_At, p.Customer_ID
       FROM Reservation_Participants p JOIN Reservations r ON r.Reservation_ID = p.Reservation_ID) x
     JOIN Customers c ON c.Customer_ID = x.Customer_ID
     WHERE c.Registered_At > x.Created_At)
  UNION ALL SELECT 'K20', 'Kayıt anında 16 yaşından küçük müşteri (BR-04)', 0,
    (SELECT COUNT(*) FROM Customers
     WHERE TIMESTAMPDIFF(YEAR, Date_of_Birth, Registered_At) < 16)
  UNION ALL SELECT 'K21', 'Rezervasyon, oluşturulmadan önce başlıyor (BR-03)', 0,
    (SELECT COUNT(*) FROM Reservations WHERE Start_Time <= Created_At)
  UNION ALL SELECT 'K22', 'Kullanılmamış bakım sebebi (silinebilir olan: Genel temizlik)', 1,
    (SELECT COUNT(*) FROM Maintenance_Reasons r
     WHERE NOT EXISTS (SELECT 1 FROM Maintenance_Blocks m WHERE m.Reason_ID = r.Reason_ID))
) AS kontroller;
