-- =========================================
-- SetPoint - Procedure testleri (test_procedures.sql)
-- Kurulum: 01 -> 02 -> 02b, sonra bu dosya. Tüm dosyayı tek seferde çalıştırın.
--
-- Not: Procedure'ler kendi transaction'larını açıp COMMIT ettiği için bu testler
-- ROLLBACK ile geri alınamaz. Testten sonra temizlik: 01 -> 02 -> 02b.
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
          IF((p_beklenen = 'HATA' AND v_code = 1644)            -- kural (SIGNAL)
             OR (p_beklenen = 'BAŞARILI' AND v_code = 0)
             OR (p_beklenen = CAST(v_code AS CHAR)),            -- belirli MySQL hatası: '1062', '1451', '1452', '3819'
             'GEÇTİ', 'KALDI'));
END #$
DELIMITER ;

-- Kontrol: 25 procedure görünmeli (7 iş + 9 web uygulaması + 9 Manager ana kayıt)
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

-- Boşluksuz numara kontrolü: P2, P3, P5 başarısız oldu; numaralar 65 ve 66 olmalı
SELECT @rid1 AS P1_Rezervasyon, @inv1 AS P1_Fatura, @rid2 AS P4_Rezervasyon, @inv2 AS P4_Fatura,
       (SELECT Last_Number FROM Document_Sequences WHERE Seq_Name = 'INVOICE') AS Sayac_66_olmali,
       (SELECT COUNT(*) FROM Reservations) AS Rezervasyon_66_olmali;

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
  "CALL sp_cancel_reservation(@rid2, 'Facility Decision', NULL, 3)");

-- ---------- C4: sp_refund ----------
SET @pay1 = (SELECT p.Payment_ID FROM Payments p JOIN Invoices i ON i.Invoice_ID = p.Invoice_ID
             WHERE i.Reservation_ID = @rid1);
CALL sp_test('P12', 'İadeyi Reception yapamaz (trigger)', 'HATA', "CALL sp_refund(@pay1, 3)");
CALL sp_test('P13', 'Accounting (Zehra) iptal edilen P1''i iade eder', 'BAŞARILI', "CALL sp_refund(@pay1, 5)");
CALL sp_test('P14', 'Aynı ödeme ikinci kez iade edilemez', 'HATA', "CALL sp_refund(@pay1, 5)");
CALL sp_test('P15', 'İptal edilmemiş R61 iade edilemez (trigger)', 'HATA', "CALL sp_refund(61, 5)");
CALL sp_test('P16', 'Olmayan ödeme iade edilemez', 'HATA', "CALL sp_refund(999, 5)");

-- ---------- C3: sp_check_in ----------
CALL sp_test('P17', 'R61''in saati gelmedi; check-in olmaz (trigger)', 'HATA', "CALL sp_check_in(61, 3)");
CALL sp_test('P18', 'Olmayan rezervasyona check-in olmaz', 'HATA', "CALL sp_check_in(999, 3)");

-- ---------- C5, C6: bakım ----------
CALL sp_test('P19', 'Reception bakım açamaz; R61 iptali de geri alınır', 'HATA',
  "CALL sp_create_maintenance(1, 2, '2026-12-16 17:00:00', '2026-12-16 19:00:00', 3, @b_x, @c_x)");
CALL sp_test('P20', 'Selin: Kort 2, 20 Aralık 10-14 bakım; R64 otomatik iptal', 'BAŞARILI',
  "CALL sp_create_maintenance(2, 2, '2026-12-20 10:00:00', '2026-12-20 14:00:00', 1, @blk, @cnt)");
CALL sp_test('P21', 'Murat bakımı arşivler', 'BAŞARILI', "CALL sp_archive_maintenance(@blk, 2)");
CALL sp_test('P22', 'Arşivlenmiş bakım tekrar arşivlenemez (trigger)', 'HATA', "CALL sp_archive_maintenance(@blk, 1)");
CALL sp_test('P23', 'Olmayan bakım arşivlenemez', 'HATA', "CALL sp_archive_maintenance(999, 1)");

-- R61 hâlâ aktif mi (P19 geri alındı mı)? R64 iptal edilip bekleyen iadelere düştü mü?
SELECT @blk AS Yeni_Blok, @cnt AS Iptal_Edilen_1_olmali,
       (SELECT COUNT(*) FROM Cancellations WHERE Reservation_ID = 61) AS R61_Iptal_0_olmali;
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

-- ---------- C8-C16: Web uygulaması procedure'leri ----------
CALL sp_test('P29', 'Aynı e-postayla ikinci üyelik -> 1062', '1062',
  "CALL sp_register_customer('Deniz', 'İkinci', 'DENIZ.KAYA@mail.com', '+905551118801', '2000-01-01', REPEAT('x', 60), @c_x)");
CALL sp_test('P30', '16 yaşından küçük üye olamaz (trigger)', 'HATA',
  "CALL sp_register_customer('Küçük', 'Oyuncu', 'kucuk@mail.com', '+905551118802', '2015-01-01', REPEAT('x', 60), @c_y)");
CALL sp_test('P31', 'Telefon biçimi yanlış -> 3819', '3819',
  "CALL sp_register_customer('Yeni', 'Üye', 'yeni.uye@mail.com', '05551118803', '2000-01-01', REPEAT('x', 60), @c_z)");
CALL sp_test('P32', 'Geçerli yeni üye', 'BAŞARILI',
  "CALL sp_register_customer('Yeni', 'Üye', 'Yeni.Uye@Mail.com', '+905551118803', '2000-01-01', REPEAT('x', 60), @c_new)");
SELECT @c_new AS Yeni_Musteri_ID,
       (SELECT Email FROM Customers WHERE Customer_ID = @c_new) AS Kucuk_Harfli_Email;

CALL sp_test('P33', 'Profil: başkasının telefonu alınamaz -> 1062', '1062',
  "CALL sp_update_customer(@c_new, 'Yeni', 'Üye', 'yeni.uye@mail.com', '+905551110001')");
CALL sp_test('P34', 'Gelecek rezervasyonu olan Deniz hesabını kapatamaz (trigger)', 'HATA',
  "CALL sp_deactivate_customer(1)");
CALL sp_test('P35', 'Katılımcı olmayan müşteri başkasının faturasını göremez', 'HATA',
  "CALL sp_my_invoice(@c_new, 61)");

-- ---------- C17-C25: Manager ana kayıt yönetimi ----------
CALL sp_test('P36', 'Aynı isimde kort eklenemez -> 1062', '1062', "CALL sp_add_court('Kort 1 - Toprak', 400, 'Active', @k_x)");
CALL sp_test('P37', 'Kort fiyatı 0 olamaz -> 3819', '3819', "CALL sp_update_court(2, 'Kort 2 - Sert', 0)");
CALL sp_test('P38', 'Gelecek rezervasyonu olan Kort 3 kapatılamaz (trigger)', 'HATA', "CALL sp_set_court_status(3, 'Closed')");
CALL sp_test('P39', 'Yeni kort eklenir (Kort 5)', 'BAŞARILI', "CALL sp_add_court('Kort 5 - Sert', 375.50, 'Active', @k_new)");
CALL sp_test('P40', 'Aynı e-postayla ikinci personel -> 1062', '1062',
  "CALL sp_add_staff('Elif', 'Yeni', 'ELIF.SEN@setpoint.com', 'Reception', REPEAT('x', 60), @s_x)");
CALL sp_test('P41', 'Kullanılmış bakım sebebi silinemez -> 1451', '1451', "CALL sp_delete_reason(5)");
CALL sp_test('P42', 'Hiç kullanılmamış bakım sebebi silinir', 'BAŞARILI', "CALL sp_delete_reason(4)");
CALL sp_test('P43', 'Silinmiş (olmayan) sebeple bakım -> 1452, iptaller de geri alınır', '1452',
  "CALL sp_create_maintenance(2, 4, '2026-12-26 08:00:00', '2026-12-26 10:00:00', 1, @b_y, @c_y2)");
CALL sp_test('P44', 'Aynı isimde bakım sebebi eklenemez -> 1062', '1062', "CALL sp_add_reason('Zemin bakımı', @r_x)");
CALL sp_test('P45', 'Murat pasif yapılır (iki Manager var)', 'BAŞARILI', "CALL sp_set_staff_active(2, FALSE)");
CALL sp_test('P46', 'Son aktif Manager (Selin) pasif yapılamaz (trigger)', 'HATA', "CALL sp_set_staff_active(1, FALSE)");
CALL sp_test('P47', 'Son aktif Manager''ın rolü değiştirilemez (trigger)', 'HATA',
  "CALL sp_update_staff(1, 'Selin', 'Aydın', 'selin.aydin@setpoint.com', 'Reception')");

-- ---------- SONUÇLAR: hepsi GEÇTİ olmalı ----------
SELECT Test, Aciklama, Beklenen, Olan, Sonuc, Mesaj FROM test_results ORDER BY Sira;
SELECT Sonuc, COUNT(*) AS Adet FROM test_results GROUP BY Sonuc;

-- Test araçlarını kaldır
DROP PROCEDURE IF EXISTS sp_test;
DROP TABLE IF EXISTS test_results;

-- Temizlik: 01 -> 02 -> 02b dosyalarını sırayla tekrar çalıştırın (sonra demo şifreleri).
