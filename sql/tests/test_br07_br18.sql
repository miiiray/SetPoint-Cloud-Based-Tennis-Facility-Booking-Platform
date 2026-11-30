-- =========================================
-- SetPoint - Eksik iş kuralı testleri: BR-07 (check-in) ve BR-18 (saat dilimi, para)
-- Kurulumdan (01 -> 02 -> 02b) sonra, tüm dosya tek seferde çalıştırılır.
-- Kendini temizler: her şey bir TRANSACTION içinde, sonda ROLLBACK.
--
-- Püf noktası: SET TIMESTAMP, sadece bu oturum için NOW()'ı değiştirir.
-- Böylece 16 Aralık'ı beklemeden "şu an 16 Aralık 17:50" diyerek check-in denenebilir.
-- =========================================
USE setpoint;

-- ---------- Test aracı (diğer test dosyalarındakiyle aynı) ----------
DROP TABLE IF EXISTS test_results;
CREATE TABLE test_results (
  Sira INT AUTO_INCREMENT PRIMARY KEY, Test VARCHAR(10), Aciklama VARCHAR(150),
  Beklenen VARCHAR(10), Olan VARCHAR(10), Hata_Kodu INT, Mesaj VARCHAR(255), Sonuc VARCHAR(6)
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
  -- 1644 = trigger/procedure kuralı (SIGNAL), 3819 = CHECK kısıtı
  INSERT INTO test_results (Test, Aciklama, Beklenen, Olan, Hata_Kodu, Mesaj, Sonuc)
  VALUES (p_test, p_aciklama, p_beklenen, IF(v_code = 0, 'BAŞARILI', 'HATA'), v_code, v_msg,
          IF((p_beklenen = 'HATA' AND v_code IN (1644, 3819)) OR (p_beklenen = 'BAŞARILI' AND v_code = 0),
             'GEÇTİ', 'KALDI'));
END #$
DELIMITER ;

START TRANSACTION;

-- ---------- BR-07: Check-in (R61: Kort 1, 16 Aralık 18:00-20:00) ----------
SET TIMESTAMP = UNIX_TIMESTAMP('2026-12-16 17:30:00');      -- "şu an" 17:30
CALL sp_test('C1', '17:30: başlangıçtan 30 dk önce check-in olmaz', 'HATA', "CALL sp_check_in(61, 3)");

SET TIMESTAMP = UNIX_TIMESTAMP('2026-12-16 17:50:00');      -- "şu an" 17:50 (pencere 17:45'te açıldı)
CALL sp_test('C2', '17:50: Elif (Reception) check-in yapar', 'BAŞARILI', "CALL sp_check_in(61, 3)");
CALL sp_test('C3', 'Yapılmış check-in değiştirilemez (Burak)', 'HATA',
  "UPDATE Reservations SET Checked_In_At = NOW(), Checked_In_By = 4 WHERE Reservation_ID = 61");

-- Durum hesaplanır (BR-07, BR-10): 21:00'de R61 Completed; 18 Aralık 12:00'de R62 No_Show
SET TIMESTAMP = UNIX_TIMESTAMP('2026-12-16 21:00:00');
SELECT 'R61, 16.12 21:00' AS An, Reservation_ID, Status FROM v_reservation_status WHERE Reservation_ID = 61;
SET TIMESTAMP = UNIX_TIMESTAMP('2026-12-18 12:00:00');
SELECT 'R62, 18.12 12:00' AS An, Reservation_ID, Status FROM v_reservation_status WHERE Reservation_ID = 62;

SET TIMESTAMP = DEFAULT;                                     -- saat normale döndü

-- ---------- BR-18: Saat dilimi ve para birimi ----------
-- Saat dilimi: veritabanı saati UTC'den 3 saat ileri (Europe/Istanbul)
SELECT @@system_time_zone AS Sistem_Saat_Dilimi, @@session.time_zone AS Oturum,
       NOW() AS Simdi, UTC_TIMESTAMP() AS UTC, TIMEDIFF(NOW(), UTC_TIMESTAMP()) AS Fark;

-- Para: bütün tutarlar TRY, kuruş hassasiyetinde DECIMAL (float değil: yuvarlama hatası yok)
SELECT TABLE_NAME, COLUMN_NAME, COLUMN_TYPE
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = 'setpoint' AND COLUMN_NAME IN ('Price_Per_Person_Hour', 'Tax_Rate')
ORDER BY TABLE_NAME;

CALL sp_test('M1', 'Negatif kort fiyatı reddedilir (CHECK)', 'HATA',
  "UPDATE Courts SET Price_Per_Person_Hour = -50 WHERE Court_ID = 1");
CALL sp_test('M2', 'Kuruşlu fiyat kabul edilir (399.99 TL)', 'BAŞARILI',
  "UPDATE Courts SET Price_Per_Person_Hour = 399.99 WHERE Court_ID = 1");

ROLLBACK;

-- ---------- SONUÇLAR: hepsi GEÇTİ olmalı ----------
SELECT Test, Aciklama, Beklenen, Olan, Sonuc, Mesaj FROM test_results ORDER BY Sira;

-- Temiz mi? R61 check-in'siz, Kort 1 fiyatı 400
SELECT (SELECT Checked_In_At FROM Reservations WHERE Reservation_ID = 61) AS R61_CheckIn_NULL,
       (SELECT Price_Per_Person_Hour FROM Courts WHERE Court_ID = 1)     AS Kort1_Fiyat_400;

DROP PROCEDURE IF EXISTS sp_test;
DROP TABLE IF EXISTS test_results;
