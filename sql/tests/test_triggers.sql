-- =========================================
-- SetPoint - Trigger testleri (test_triggers.sql)
-- 02b_logic.sql'den AYRI bir dosyadır. Kurulum: 01 -> 02 -> 02b, sonra bu dosya.
--
-- Nasıl çalışır?
--  * Her test bir SQL komutudur ve sp_test prosedürüyle çalıştırılır.
--  * sp_test komutu dener; hata olursa yakalar, betik DURMAZ.
--  * Sonuç test_results tablosuna yazılır: beklenen mi oldu? -> GEÇTİ / KALDI
--  * Tüm testler bir TRANSACTION içinde. Sonda ROLLBACK yapılır:
--    testlerin eklediği/değiştirdiği her şey geri alınır, veritabanı temiz kalır.
--  * test_results MEMORY tablosudur; ROLLBACK onu silmez, sonuçlar görünür.
-- Tüm dosyayı tek seferde çalıştırın (Cmd+A, Run).
-- =========================================
USE setpoint;

-- ---------- Hazırlık ----------
DROP TABLE IF EXISTS test_results;
CREATE TABLE test_results (
  Sira       INT AUTO_INCREMENT PRIMARY KEY,
  Test       VARCHAR(10),
  Aciklama   VARCHAR(150),
  Beklenen   VARCHAR(10),
  Olan       VARCHAR(10),
  Hata_Kodu  INT,
  Mesaj      VARCHAR(255),
  Sonuc      VARCHAR(6)
) ENGINE = MEMORY;

DROP PROCEDURE IF EXISTS sp_test;
DELIMITER #$
CREATE PROCEDURE sp_test(IN p_test VARCHAR(10), IN p_aciklama VARCHAR(150),
                         IN p_beklenen VARCHAR(10), IN p_sql TEXT)
BEGIN
  DECLARE v_code INT DEFAULT 0;
  DECLARE v_msg  VARCHAR(255) DEFAULT NULL;
  -- Hata olursa betik durmasın: kodu ve mesajı yakala, devam et
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_code = MYSQL_ERRNO, v_msg = MESSAGE_TEXT;
  END;

  SET @sql_test = p_sql;
  PREPARE st FROM @sql_test;
  EXECUTE st;
  DEALLOCATE PREPARE st;

  INSERT INTO test_results (Test, Aciklama, Beklenen, Olan, Hata_Kodu, Mesaj, Sonuc)
  VALUES (p_test, p_aciklama, p_beklenen,
          IF(v_code = 0, 'BAŞARILI', 'HATA'), v_code, v_msg,
          IF((p_beklenen = 'HATA' AND v_code = 1644)            -- trigger kuralı (SIGNAL)
             OR (p_beklenen = 'BAŞARILI' AND v_code = 0)
             OR (p_beklenen = CAST(v_code AS CHAR)),            -- belirli MySQL hatası, örn. '1451'
             'GEÇTİ', 'KALDI'));
END #$
DELIMITER ;

-- Kontrol: 27 trigger görünmeli
SELECT COUNT(*) AS Trigger_Sayisi FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'setpoint';

START TRANSACTION;

-- ---------- B1, B2: Customers ----------
CALL sp_test('T21', '16 yaşından küçük müşteri eklenemez', 'HATA',
  "INSERT INTO Customers (First_Name, Last_Name, Email, Phone, Date_of_Birth, Password_Hash)
   VALUES ('Genç', 'Oyuncu', 'genc@mail.com', '+905551119999', '2011-03-01', REPEAT('x', 60))");
CALL sp_test('T22', 'Gelecek rezervasyonu olan (Deniz, R61) pasif yapılamaz', 'HATA',
  "UPDATE Customers SET Is_Active = FALSE WHERE Customer_ID = 1");
CALL sp_test('T23', 'Gelecekte katılımcı olan (Ece, R61) pasif yapılamaz', 'HATA',
  "UPDATE Customers SET Is_Active = FALSE WHERE Customer_ID = 3");
CALL sp_test('T24a', 'Gelecek rezervasyonu olmayan Defne pasif yapılabilir', 'BAŞARILI',
  "UPDATE Customers SET Is_Active = FALSE WHERE Customer_ID = 15");
CALL sp_test('T24b', 'Defne tekrar aktif yapılabilir', 'BAŞARILI',
  "UPDATE Customers SET Is_Active = TRUE WHERE Customer_ID = 15");

-- ---------- B3, B4, B5: Reservations ----------
CALL sp_test('T25', 'Geçmiş tarihe rezervasyon yapılamaz', 'HATA',
  "INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (7, 1, '2026-11-01 10:00:00', '2026-11-01 11:00:00')");
CALL sp_test('T26', 'Kapalı korta (Kort 4) rezervasyon yapılamaz', 'HATA',
  "INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (7, 4, '2026-12-22 10:00:00', '2026-12-22 11:00:00')");
CALL sp_test('T27', 'Pasif müşteri (Hakan) rezervasyon yapamaz', 'HATA',
  "INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (16, 1, '2026-12-22 10:00:00', '2026-12-22 11:00:00')");
CALL sp_test('T28', 'Dolu saate (Kort 1, R61) rezervasyon yapılamaz', 'HATA',
  "INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (7, 1, '2026-12-16 19:00:00', '2026-12-16 20:00:00')");
CALL sp_test('T29', 'Bakım saatine (Kort 3, 17 Aralık) rezervasyon yapılamaz', 'HATA',
  "INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (7, 3, '2026-12-17 09:00:00', '2026-12-17 10:00:00')");
CALL sp_test('T30', 'Ali aynı saatte R61 katılımcısı; başka kortta olamaz', 'HATA',
  "INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (2, 2, '2026-12-16 19:00:00', '2026-12-16 20:00:00')");
CALL sp_test('T31', 'Rezervasyon saati değiştirilemez', 'HATA',
  "UPDATE Reservations SET Start_Time = '2026-12-16 17:00:00' WHERE Reservation_ID = 61");
CALL sp_test('T32', 'Check-in''i Accounting (Zehra) yapamaz', 'HATA',
  "UPDATE Reservations SET Checked_In_At = NOW(), Checked_In_By = 5 WHERE Reservation_ID = 61");
CALL sp_test('T33', 'Rezervasyon silinemez', 'HATA',
  "DELETE FROM Reservations WHERE Reservation_ID = 47");
CALL sp_test('T34', 'Arka arkaya saat serbest (R61 20:00 bitiyor) -> R101', 'BAŞARILI',
  "INSERT INTO Reservations (Reservation_ID, Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (101, 7, 1, '2026-12-16 20:00:00', '2026-12-16 21:00:00')");
CALL sp_test('T35', 'İptal edilen R60''ın saati boşa çıktı -> R102', 'BAŞARILI',
  "INSERT INTO Reservations (Reservation_ID, Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (102, 8, 1, '2026-12-20 09:00:00', '2026-12-20 10:00:00')");
CALL sp_test('T36', 'İptal edilmiş rezervasyona (R60) check-in yapılamaz', 'HATA',
  "UPDATE Reservations SET Checked_In_At = NOW(), Checked_In_By = 3 WHERE Reservation_ID = 60");
CALL sp_test('T37', 'Yeni rezervasyon check-in bilgisiyle eklenemez', 'HATA',
  "INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time, Checked_In_At, Checked_In_By)
   VALUES (7, 2, '2026-12-23 10:00:00', '2026-12-23 11:00:00', NOW(), 3)");

-- ---------- B6: Reservation_Participants ----------
CALL sp_test('T38', 'Hazırlık: R103 (Elif, Kort 2, 16 Aralık 19-20)', 'BAŞARILI',
  "INSERT INTO Reservations (Reservation_ID, Customer_ID, Court_ID, Start_Time, End_Time)
   VALUES (103, 11, 2, '2026-12-16 19:00:00', '2026-12-16 20:00:00')");
CALL sp_test('T39', 'Faturası kesilmiş R61''e katılımcı eklenemez', 'HATA',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (61, 5)");
CALL sp_test('T40', 'Rezervasyonu yapan kendini katılımcı ekleyemez', 'HATA',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (101, 7)");
CALL sp_test('T41', 'Pasif üye (Hakan) katılımcı olamaz', 'HATA',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (101, 16)");
CALL sp_test('T42', 'Ali aynı saatte R61''de; R103''e katılımcı olamaz', 'HATA',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (103, 2)");
CALL sp_test('T43a', '1. katılımcı (Can) R101''e eklenir', 'BAŞARILI',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (101, 4)");
CALL sp_test('T43b', '2. katılımcı (Mert) R101''e eklenir', 'BAŞARILI',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (101, 6)");
CALL sp_test('T43c', '3. katılımcı (Ayşe) R101''e eklenir', 'BAŞARILI',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (101, 9)");
CALL sp_test('T44', '4. katılımcı eklenemez (en fazla 4 kişi)', 'HATA',
  "INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (101, 13)");
CALL sp_test('T45', 'Katılımcı değiştirilemez', 'HATA',
  "UPDATE Reservation_Participants SET Customer_ID = 5 WHERE Reservation_ID = 101 AND Customer_ID = 4");
CALL sp_test('T46', 'Katılımcı silinemez', 'HATA',
  "DELETE FROM Reservation_Participants WHERE Reservation_ID = 41");

-- ---------- B7: Cancellations ----------
CALL sp_test('T47', 'Başlamış/geçmiş rezervasyon (R53) iptal edilemez', 'HATA',
  "INSERT INTO Cancellations (Reservation_ID, Cancelled_At, Cancel_Reason) VALUES (53, NOW(), 'Customer Request')");
CALL sp_test('T48', 'Müşteri son 24 saatte iptal edemez (R61)', 'HATA',
  "INSERT INTO Cancellations (Reservation_ID, Cancelled_At, Cancel_Reason) VALUES (61, '2026-12-16 10:00:00', 'Customer Request')");
CALL sp_test('T49', 'Tesis iptalini Reception (Elif) yapamaz', 'HATA',
  "INSERT INTO Cancellations (Reservation_ID, Cancelled_At, Cancel_Reason, Cancelled_By) VALUES (62, NOW(), 'Maintenance', 3)");
CALL sp_test('T50', 'Müşteri 24 saatten önce iptal eder (R62)', 'BAŞARILI',
  "INSERT INTO Cancellations (Reservation_ID, Cancelled_At, Cancel_Reason) VALUES (62, NOW(), 'Customer Request')");
CALL sp_test('T51', 'İptal kaydı değiştirilemez', 'HATA',
  "UPDATE Cancellations SET Cancel_Reason = 'Facility Decision', Cancelled_By = 1 WHERE Reservation_ID = 48");
CALL sp_test('T52', 'İptal kaydı silinemez', 'HATA',
  "DELETE FROM Cancellations WHERE Reservation_ID = 48");

-- ---------- B8: Invoices, Payments ----------
CALL sp_test('T53', 'Hazırlık: R101 için fatura INV-000101', 'BAŞARILI',
  "INSERT INTO Invoices (Invoice_ID, Invoice_Number, Reservation_ID, Issued_At, Price_Per_Person_Hour, Tax_Rate)
   VALUES (101, 'INV-000101', 101, NOW(), 400.00, 0.20)");
CALL sp_test('T54', 'Fatura değiştirilemez', 'HATA',
  "UPDATE Invoices SET Price_Per_Person_Hour = 1 WHERE Invoice_ID = 41");
CALL sp_test('T55', 'Fatura silinemez', 'HATA',
  "DELETE FROM Invoices WHERE Invoice_ID = 41");
CALL sp_test('T56', 'Tesiste ödemeyi Accounting (Zehra) alamaz', 'HATA',
  "INSERT INTO Payments (Invoice_ID, Payment_Channel, Payment_Method, Paid_At, Received_By) VALUES (101, 'Desk', 'Cash', NOW(), 5)");
CALL sp_test('T57', 'Tesiste ödemeyi pasif Reception (Emre) alamaz', 'HATA',
  "INSERT INTO Payments (Invoice_ID, Payment_Channel, Payment_Method, Paid_At, Received_By) VALUES (101, 'Desk', 'Cash', NOW(), 6)");
CALL sp_test('T58', 'Tesiste ödemeyi aktif Reception (Elif) alır', 'BAŞARILI',
  "INSERT INTO Payments (Payment_ID, Invoice_ID, Payment_Channel, Payment_Method, Paid_At, Received_By) VALUES (101, 101, 'Desk', 'Cash', NOW(), 3)");
CALL sp_test('T59', 'Ödeme değiştirilemez', 'HATA',
  "UPDATE Payments SET Payment_Method = 'Cash' WHERE Payment_ID = 42");
CALL sp_test('T60', 'Ödeme silinemez', 'HATA',
  "DELETE FROM Payments WHERE Payment_ID = 41");

-- ---------- B9: Refunds ----------
CALL sp_test('T61', 'İadeyi Reception (Elif) onaylayamaz', 'HATA',
  "INSERT INTO Refunds (Payment_ID, Refunded_At, Refunded_By) VALUES (58, NOW(), 3)");
CALL sp_test('T62', 'İptal edilmemiş (No_Show R47) ödeme iade edilmez', 'HATA',
  "INSERT INTO Refunds (Payment_ID, Refunded_At, Refunded_By) VALUES (47, NOW(), 5)");
CALL sp_test('T63', 'İade, iptalden (28 Kasım) önceki bir zamanda olamaz', 'HATA',
  "INSERT INTO Refunds (Payment_ID, Refunded_At, Refunded_By) VALUES (60, '2026-11-27 10:00:00', 5)");
CALL sp_test('T64', 'Bekleyen iade (R58) Accounting tarafından yapılır', 'BAŞARILI',
  "INSERT INTO Refunds (Payment_ID, Refunded_At, Refunded_By) VALUES (58, NOW(), 5)");
CALL sp_test('T65', 'İade kaydı değiştirilemez', 'HATA',
  "UPDATE Refunds SET Refunded_At = NOW() WHERE Payment_ID = 48");
CALL sp_test('T66', 'İade kaydı silinemez', 'HATA',
  "DELETE FROM Refunds WHERE Payment_ID = 48");

-- ---------- B10: Maintenance_Blocks ----------
CALL sp_test('T67', 'Bakımı Reception (Elif) oluşturamaz', 'HATA',
  "INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By) VALUES (2, 1, '2026-12-25 08:00:00', '2026-12-25 10:00:00', 3)");
CALL sp_test('T68', 'Pasif sebep (Yağmur hasarı) seçilemez', 'HATA',
  "INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By) VALUES (2, 5, '2026-12-25 08:00:00', '2026-12-25 10:00:00', 1)");
CALL sp_test('T69', 'Geçmiş bir zamana bakım eklenemez', 'HATA',
  "INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By) VALUES (2, 1, '2026-11-01 08:00:00', '2026-11-01 10:00:00', 1)");
CALL sp_test('T70', 'Aynı kortta çakışan ikinci bakım eklenemez', 'HATA',
  "INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By) VALUES (3, 1, '2026-12-17 09:00:00', '2026-12-17 10:00:00', 1)");
CALL sp_test('T71', 'Aktif rezervasyonla (R64) çakışan bakım eklenemez', 'HATA',
  "INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By) VALUES (2, 1, '2026-12-20 11:00:00', '2026-12-20 12:00:00', 1)");
CALL sp_test('T72', 'Manager (Selin) boş saate bakım ekler -> Blok 101', 'BAŞARILI',
  "INSERT INTO Maintenance_Blocks (Block_ID, Court_ID, Reason_ID, Start_Time, End_Time, Created_By) VALUES (101, 2, 1, '2026-12-25 08:00:00', '2026-12-25 10:00:00', 1)");
CALL sp_test('T73', 'Bakım saati düzenlenemez', 'HATA',
  "UPDATE Maintenance_Blocks SET End_Time = '2026-12-25 11:00:00' WHERE Block_ID = 101");
CALL sp_test('T74', 'Arşivlemeyi Reception (Elif) yapamaz', 'HATA',
  "UPDATE Maintenance_Blocks SET Archived_By = 3, Archived_At = NOW() WHERE Block_ID = 101");
CALL sp_test('T75', 'Manager (Murat) bakımı arşivler', 'BAŞARILI',
  "UPDATE Maintenance_Blocks SET Archived_By = 2, Archived_At = NOW() WHERE Block_ID = 101");
CALL sp_test('T76', 'Arşivlenmiş bakım tekrar değiştirilemez', 'HATA',
  "UPDATE Maintenance_Blocks SET Archived_By = 1 WHERE Block_ID = 101");
CALL sp_test('T77', 'Bakım silinemez', 'HATA',
  "DELETE FROM Maintenance_Blocks WHERE Block_ID = 101");

-- ---------- B11: Staff ----------
CALL sp_test('T78', 'İki Manager varken Murat pasif yapılabilir', 'BAŞARILI',
  "UPDATE Staff SET Is_Active = FALSE WHERE Staff_ID = 2");
CALL sp_test('T79', 'Son aktif Manager (Selin) pasif yapılamaz', 'HATA',
  "UPDATE Staff SET Is_Active = FALSE WHERE Staff_ID = 1");
CALL sp_test('T80', 'Son aktif Manager''ın rolü değiştirilemez', 'HATA',
  "UPDATE Staff SET Role = 'Reception' WHERE Staff_ID = 1");

-- ---------- B12: Courts ----------
CALL sp_test('T81', 'Gelecekte rezervasyonu olan Kort 1 kapatılamaz', 'HATA',
  "UPDATE Courts SET Status = 'Closed' WHERE Court_ID = 1");
CALL sp_test('T82', 'Kort fiyatı değişebilir (eski faturalar etkilenmez)', 'BAŞARILI',
  "UPDATE Courts SET Price_Per_Person_Hour = 420.00 WHERE Court_ID = 1");

-- ---------- B13: Ana kayıtlar silinemez (bakım sebebi hariç: kullanılmamışsa silinir, kullanılmışsa FK 1451) ----------
CALL sp_test('T83', 'Müşteri silinemez', 'HATA', "DELETE FROM Customers WHERE Customer_ID = 15");
CALL sp_test('T84', 'Personel silinemez', 'HATA', "DELETE FROM Staff WHERE Staff_ID = 6");
CALL sp_test('T85', 'Kort silinemez', 'HATA', "DELETE FROM Courts WHERE Court_ID = 4");
CALL sp_test('T86', 'Kullanılmış bakım sebebi silinemez (FK -> 1451)', '1451', "DELETE FROM Maintenance_Reasons WHERE Reason_ID = 5");
CALL sp_test('T87', 'Hiç kullanılmamış bakım sebebi silinebilir', 'BAŞARILI', "DELETE FROM Maintenance_Reasons WHERE Reason_ID = 4");

-- ---------- Temizlik: tüm test değişikliklerini geri al ----------
ROLLBACK;

-- SONUÇLAR: hepsi GEÇTİ olmalı
SELECT Test, Aciklama, Beklenen, Olan, Sonuc, Mesaj FROM test_results ORDER BY Sira;

-- Özet
SELECT Sonuc, COUNT(*) AS Adet FROM test_results GROUP BY Sonuc;

-- Veritabanı temiz mi? (ROLLBACK sonrası seed değerleri)
SELECT
  (SELECT COUNT(*) FROM Reservations)       AS Rezervasyon_64,
  (SELECT COUNT(*) FROM Cancellations)      AS Iptal_9,
  (SELECT COUNT(*) FROM Refunds)            AS Iade_7,
  (SELECT COUNT(*) FROM Maintenance_Blocks) AS Bakim_6,
  (SELECT COUNT(*) FROM Maintenance_Reasons) AS Sebep_5,
  (SELECT COUNT(*) FROM Staff WHERE Is_Active = TRUE AND Role = 'Manager') AS Aktif_Manager_2;

-- Test araçlarını kaldır (veritabanında kalmasın)
DROP PROCEDURE IF EXISTS sp_test;
DROP TABLE IF EXISTS test_results;
