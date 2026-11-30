-- =========================================
-- SetPoint - Eşzamanlılık testi: SELECT ... FOR UPDATE (test_for_update.sql)
-- Soru: İki kişi aynı kortu, aynı saati, aynı anda ayırmaya çalışırsa ne olur?
-- Çözüm: sp_book_and_pay ilk adımda kort satırını kilitler (FOR UPDATE);
--        ikinci işlem birincisi bitene kadar bekler, sonra trigger çakışmayı görür.
--
-- İKİ AYRI BAĞLANTI gerekir (aynı bağlantıdaki iki sekme aynı oturumu paylaşabilir):
--   Pencere A: SetPoint Local (root)
--   Pencere B: SetPoint - Elif (Reception)  [sp_book_and_pay çalıştırma yetkisi var]
-- Komutlar TEK TEK çalıştırılır (Shift+Cmd+Enter), sıra önemlidir.
-- Veriyi değiştirir: test sonunda 01 -> 02 -> 02b ile temizleyin.
-- =========================================

-- ---------- TEST 1: ikinci işlem bekler, sonra reddedilir ----------
-- [A-1] Pencere A
USE setpoint;
START TRANSACTION;
SELECT Court_ID, Court_Name FROM Courts WHERE Court_ID = 2 FOR UPDATE;   -- Kort 2 kilitlendi

-- [B-1] Pencere B: aynı kort, aynı saat
-- CALL setpoint.sp_book_and_pay(8, 2, '2026-12-22 14:00:00', 1, '', 'Desk', 'Cash', 3, @r, @i);
-- Beklenen: "Executing SQL ..." -> BEKLİYOR (A kilidi tutuyor)

-- [A-2] Pencere A: o saate rezervasyonu ekle ve bitir
INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
VALUES (7, 2, '2026-12-22 14:00:00', '2026-12-22 15:00:00');
COMMIT;                                                                   -- kilit bırakıldı

-- [B-1 sonucu] Pencere B hemen devam eder:
-- MySQL Error (1644): Bu kort seçilen saatte dolu (BR-01).

-- ---------- TEST 2: kilit bırakılmazsa bekleme süresi dolar ----------
-- [A-3] Pencere A
START TRANSACTION;
SELECT Court_ID, Court_Name FROM Courts WHERE Court_ID = 2 FOR UPDATE;

-- [B-2] Pencere B: aynı kort, boş bir saat
-- CALL setpoint.sp_book_and_pay(8, 2, '2026-12-22 16:00:00', 1, '', 'Desk', 'Cash', 3, @r, @i);
-- Beklenen: ~50 sn bekler (innodb_lock_wait_timeout), sonra
-- MySQL Error (1205): Lock wait timeout exceeded; try restarting transaction

-- [A-4] Pencere A: kilidi bırak ve kontrol et
ROLLBACK;
SELECT
  (SELECT COUNT(*) FROM Reservations)                       AS Rezervasyon_65,   -- 64 seed + A'nın 1 kaydı
  (SELECT Last_Number FROM Document_Sequences)              AS Fatura_Sayaci_64, -- B'nin denemeleri numara harcamadı
  (SELECT COUNT(*) FROM Reservations
   WHERE Court_ID = 2 AND Start_Time = '2026-12-22 14:00:00') AS O_Saatte_Rez_1;  -- çift rezervasyon yok
