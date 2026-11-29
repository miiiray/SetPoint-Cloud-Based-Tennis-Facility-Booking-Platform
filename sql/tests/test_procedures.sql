-- =========================================
-- SetPoint - Procedure testleri (test_procedures.sql)
-- Kurulum: 01 -> 02 -> 03, sonra bu dosya. Tüm dosyayı tek seferde çalıştırın.
--
-- Not: Procedure'ler kendi transaction'larını açıp COMMIT ettiği için bu testler
-- ROLLBACK ile geri alınamaz. Testten sonra temizlik: 01 -> 02 -> 03.
-- =========================================
USE setpoint;

-- ---------- Hazırlık: test aracı (trigger testlerindekiyle aynı) ----------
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
          IF((p_beklenen = 'HATA' AND v_code = 1644) OR (p_beklenen = 'BAŞARILI' AND v_code = 0),
             'GEÇTİ', 'KALDI'));
END #$
DELIMITER ;

-- Kontrol: 7 procedure görünmeli
SELECT ROUTINE_NAME FROM information_schema.ROUTINES
WHERE ROUTINE_SCHEMA = 'setpoint' AND ROUTINE_NAME LIKE 'sp\_%' AND ROUTINE_NAME <> 'sp_test'
ORDER BY ROUTINE_NAME;

-- ---------- C1: sp_book_and_pay ----------
CALL sp_test('P1', 'Selin: Kort 2, 22 Aralık 10-12, katılımcı Can+Mert, online', 'BAŞARILI',
  "CALL sp_book_and_pay(7, 2, '2026-12-22 10:00:00', 2, '4,6', 'Online', 'Card', NULL, @rid1, @inv1)");
CALL sp_test('P2', 'Aynı kort/saat dolu -> hepsi geri alınır', 'HATA',
  "CALL sp_book_and_pay(8, 2, '2026-12-22 11:00:00', 1, '', 'Online', 'Card', NULL, @rid_x, @inv_x)");
CALL sp_test('P3', 'Katılımcı pasif (Hakan) -> rezervasyon da geri alınır', 'HATA',
  "CALL sp_book_and_pay(8, 1, '2026-12-22 14:00:00', 1, '16', 'Online', 'Card', NULL, @rid_y, @inv_y)");
CALL sp_test('P4', 'Ayşe: Kort 3, 23 Aralık 18-19, tesiste nakit (Elif)', 'BAŞARILI',
  "CALL sp_book_and_pay(9, 3, '2026-12-23 18:00:00', 1, '', 'Desk', 'Cash', 3, @rid2, @inv2)");
CALL sp_test('P5', 'Tesiste ödemeyi Accounting alamaz -> geri alınır', 'HATA',
  "CALL sp_book_and_pay(9, 1, '2026-12-23 20:00:00', 1, '', 'Desk', 'Cash', 5, @rid_z, @inv_z)");

-- Boşluksuz numara kontrolü: P2, P3, P5 başarısız oldu; numaralar 25 ve 26 olmalı
SELECT @rid1 AS P1_Rezervasyon, @inv1 AS P1_Fatura, @rid2 AS P4_Rezervasyon, @inv2 AS P4_Fatura,
       (SELECT Last_Number FROM Document_Sequences WHERE Seq_Name = 'INVOICE') AS Sayac_26_olmali,
       (SELECT COUNT(*) FROM Reservations) AS Rezervasyon_26_olmali;

-- P1 tutarı: 350 TL x 3 kişi x 2 saat = 2100 TL
SELECT Invoice_Number, Price_Per_Person_Hour, Player_Count, Duration_Hours, Grand_Total, Net_Amount, Tax_Amount
FROM v_invoice_totals WHERE Reservation_ID IN (@rid1, @rid2);

-- ---------- C2: sp_cancel_reservation ----------
CALL sp_test('P6', 'Başkasının (Burak) rezervasyonunu iptal edemez', 'HATA',
  "CALL sp_cancel_reservation(@rid1, 'Customer Request', 8, NULL)");
CALL sp_test('P7', 'Katılımcı (Can) iptal edemez', 'HATA',
  "CALL sp_cancel_reservation(@rid1, 'Customer Request', 4, NULL)");
CALL sp_test('P8', 'Sahibi (Selin) 24 saatten önce iptal eder', 'BAŞARILI',
  "CALL sp_cancel_reservation(@rid1, 'Customer Request', 7, NULL)");
CALL sp_test('P9', 'Aynı rezervasyon ikinci kez iptal edilemez', 'HATA',
  "CALL sp_cancel_reservation(@rid1, 'Customer Request', 7, NULL)");
CALL sp_test('P10', 'Olmayan rezervasyon iptal edilemez', 'HATA',
  "CALL sp_cancel_reservation(999, 'Customer Request', 7, NULL)");
CALL sp_test('P11', 'Tesis iptalini Reception yapamaz (trigger)', 'HATA',
  "CALL sp_cancel_reservation(@rid2, 'Other', NULL, 3)");

-- ---------- C4: sp_refund ----------
SET @pay1 = (SELECT p.Payment_ID FROM Payments p JOIN Invoices i ON i.Invoice_ID = p.Invoice_ID
             WHERE i.Reservation_ID = @rid1);
CALL sp_test('P12', 'İadeyi Reception yapamaz (trigger)', 'HATA', "CALL sp_refund(@pay1, 3)");
CALL sp_test('P13', 'Accounting (Zehra) iptal edilen P1''i iade eder', 'BAŞARILI', "CALL sp_refund(@pay1, 5)");
CALL sp_test('P14', 'Aynı ödeme ikinci kez iade edilemez', 'HATA', "CALL sp_refund(@pay1, 5)");
CALL sp_test('P15', 'İptal edilmemiş R21 iade edilemez (trigger)', 'HATA', "CALL sp_refund(21, 5)");
CALL sp_test('P16', 'Olmayan ödeme iade edilemez', 'HATA', "CALL sp_refund(999, 5)");

-- ---------- C3: sp_check_in ----------
CALL sp_test('P17', 'R21''in saati gelmedi; check-in olmaz (trigger)', 'HATA', "CALL sp_check_in(21, 3)");
CALL sp_test('P18', 'Olmayan rezervasyona check-in olmaz', 'HATA', "CALL sp_check_in(999, 3)");

-- ---------- C5, C6: bakım ----------
CALL sp_test('P19', 'Reception bakım açamaz; R21 iptali de geri alınır', 'HATA',
  "CALL sp_create_maintenance(1, 2, '2026-12-16 17:00:00', '2026-12-16 19:00:00', 3, @b_x, @c_x)");
CALL sp_test('P20', 'Selin: Kort 2, 20 Aralık 10-14 bakım; R24 otomatik iptal', 'BAŞARILI',
  "CALL sp_create_maintenance(2, 2, '2026-12-20 10:00:00', '2026-12-20 14:00:00', 1, @blk, @cnt)");
CALL sp_test('P21', 'Murat bakımı arşivler', 'BAŞARILI', "CALL sp_archive_maintenance(@blk, 2)");
CALL sp_test('P22', 'Arşivlenmiş bakım tekrar arşivlenemez (trigger)', 'HATA', "CALL sp_archive_maintenance(@blk, 1)");
CALL sp_test('P23', 'Olmayan bakım arşivlenemez', 'HATA', "CALL sp_archive_maintenance(999, 1)");

-- R21 hâlâ aktif mi (P19 geri alındı mı)? R24 iptal edilip bekleyen iadelere düştü mü?
SELECT @blk AS Yeni_Blok, @cnt AS Iptal_Edilen_1_olmali,
       (SELECT COUNT(*) FROM Cancellations WHERE Reservation_ID = 21) AS R21_Iptal_0_olmali;
SELECT Reservation_ID, Invoice_Number, Customer_Name, Cancel_Reason, Refund_Amount
FROM v_pending_refunds ORDER BY Reservation_ID;

-- ---------- C7: sp_anonymize_customer ----------
CALL sp_test('P24', 'Anonimleştirmeyi Reception yapamaz', 'HATA', "CALL sp_anonymize_customer(15, 3)");
CALL sp_test('P25', 'Gelecek rezervasyonu olan Deniz anonimleştirilemez (trigger)', 'HATA',
  "CALL sp_anonymize_customer(1, 1)");
CALL sp_test('P26', 'Selin (Manager) Defne''yi anonimleştirir', 'BAŞARILI', "CALL sp_anonymize_customer(15, 1)");
CALL sp_test('P27', 'Zaten anonim müşteri tekrar anonimleştirilemez', 'HATA', "CALL sp_anonymize_customer(15, 1)");
CALL sp_test('P28', 'Olmayan müşteri anonimleştirilemez', 'HATA', "CALL sp_anonymize_customer(999, 1)");

SELECT Customer_ID, First_Name, Last_Name, Email, Phone, Date_of_Birth, Is_Active
FROM Customers WHERE Customer_ID = 15;

-- ---------- SONUÇLAR: hepsi GEÇTİ olmalı ----------
SELECT Test, Aciklama, Beklenen, Olan, Sonuc, Mesaj FROM test_results ORDER BY Sira;
SELECT Sonuc, COUNT(*) AS Adet FROM test_results GROUP BY Sonuc;

-- Test araçlarını kaldır
DROP PROCEDURE IF EXISTS sp_test;
DROP TABLE IF EXISTS test_results;

-- Temizlik: 01 -> 02 -> 03 dosyalarını sırayla tekrar çalıştırın.
