-- =========================================
-- SetPoint - 02b_logic.sql
-- View'lar, trigger'lar, prosedürler ve roller (iş kurallarının veritabanı tarafı)
-- Çalıştırma sırası: 01 -> 02 -> 02b -> 03 (dosya adlarının alfabetik sırası)
-- Neden seed'den (02) SONRA? Trigger'lar sadece yeni işlemleri kontrol eder;
-- geçmiş tarihli test verisi trigger'lar kurulmadan önce yüklenir.
-- =========================================
USE setpoint;

-- =========================================
-- BÖLÜM A: VIEW'LAR (hesaplanan değerler)
-- =========================================

-- A1) Rezervasyon durumu, süre ve kişi sayısı (BR-10, hocanın "saklanan durum" itirazı)
CREATE OR REPLACE VIEW v_reservation_status AS
SELECT
  r.Reservation_ID,
  r.Customer_ID,
  r.Court_ID,
  r.Start_Time,
  r.End_Time,
  TIMESTAMPDIFF(HOUR, r.Start_Time, r.End_Time) AS Duration_Hours,
  1 + COUNT(p.Customer_ID)                      AS Player_Count,
  CASE
    WHEN c.Reservation_ID IS NOT NULL THEN 'Cancelled'
    WHEN NOW() < r.End_Time           THEN 'Upcoming'
    WHEN r.Checked_In_At IS NOT NULL  THEN 'Completed'
    ELSE                                   'No_Show'
  END AS Status
FROM Reservations r
LEFT JOIN Reservation_Participants p ON p.Reservation_ID = r.Reservation_ID
LEFT JOIN Cancellations c            ON c.Reservation_ID = r.Reservation_ID
GROUP BY r.Reservation_ID, c.Reservation_ID;

-- A2) Fatura tutarları: genel toplam, matrah, KDV (BR-10, Lab 2'deki 3NF ihlalinin çözümü)
CREATE OR REPLACE VIEW v_invoice_totals AS
SELECT
  i.Invoice_ID,
  i.Invoice_Number,
  i.Reservation_ID,
  i.Issued_At,
  i.Price_Per_Person_Hour,
  i.Tax_Rate,
  s.Player_Count,
  s.Duration_Hours,
  ROUND(i.Price_Per_Person_Hour * s.Player_Count * s.Duration_Hours, 2)                    AS Grand_Total,
  ROUND(i.Price_Per_Person_Hour * s.Player_Count * s.Duration_Hours / (1 + i.Tax_Rate), 2) AS Net_Amount,
  ROUND(i.Price_Per_Person_Hour * s.Player_Count * s.Duration_Hours, 2)
    - ROUND(i.Price_Per_Person_Hour * s.Player_Count * s.Duration_Hours / (1 + i.Tax_Rate), 2) AS Tax_Amount
FROM Invoices i
JOIN v_reservation_status s ON s.Reservation_ID = i.Reservation_ID;

-- A3) Ödeme durumu: Paid / Refunded (BR-08, BR-11)
CREATE OR REPLACE VIEW v_payment_status AS
SELECT
  p.Payment_ID,
  t.Invoice_Number,
  t.Reservation_ID,
  p.Payment_Channel,
  p.Payment_Method,
  p.Paid_At,
  p.Received_By,
  t.Grand_Total AS Amount,
  CASE WHEN f.Refund_ID IS NOT NULL THEN 'Refunded' ELSE 'Paid' END AS Payment_Status,
  f.Refunded_At,
  f.Refunded_By
FROM Payments p
JOIN v_invoice_totals t ON t.Invoice_ID = p.Invoice_ID
LEFT JOIN Refunds f     ON f.Payment_ID = p.Payment_ID;

-- A4) Bekleyen iadeler: iptal edilmiş + ödenmiş + henüz iade edilmemiş (BR-11)
CREATE OR REPLACE VIEW v_pending_refunds AS
SELECT
  c.Reservation_ID,
  t.Invoice_Number,
  p.Payment_ID,
  CONCAT(cu.First_Name, ' ', cu.Last_Name) AS Customer_Name,
  c.Cancel_Reason,
  c.Cancelled_At,
  p.Payment_Channel,
  p.Payment_Method,
  t.Grand_Total AS Refund_Amount
FROM Cancellations c
JOIN Reservations r     ON r.Reservation_ID = c.Reservation_ID
JOIN Customers cu       ON cu.Customer_ID   = r.Customer_ID
JOIN v_invoice_totals t ON t.Reservation_ID = c.Reservation_ID
JOIN Payments p         ON p.Invoice_ID     = t.Invoice_ID
LEFT JOIN Refunds f     ON f.Payment_ID     = p.Payment_ID
WHERE f.Refund_ID IS NULL;

-- A5) Personel için maskeli müşteri listesi (BR-17, KVKK)
CREATE OR REPLACE VIEW v_customers_masked AS
SELECT
  Customer_ID,
  First_Name,
  Last_Name,
  CONCAT(LEFT(Email, 2), '***', SUBSTRING(Email, LOCATE('@', Email))) AS Email_Masked,
  CASE
    WHEN Phone LIKE 'ANON%' THEN Phone
    ELSE CONCAT(LEFT(Phone, 6), '****', RIGHT(Phone, 4))
  END AS Phone_Masked,
  Is_Active
FROM Customers;

-- A6) Kort doluluk takvimi: gelecekteki dolu saatler, kişisel bilgi olmadan (BR-01, BR-17)
CREATE OR REPLACE VIEW v_court_schedule AS
SELECT r.Court_ID, co.Court_Name, r.Start_Time, r.End_Time, 'Reserved' AS Busy_Type
FROM Reservations r
JOIN Courts co ON co.Court_ID = r.Court_ID
WHERE r.End_Time > NOW()
  AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
UNION ALL
SELECT m.Court_ID, co.Court_Name, m.Start_Time, m.End_Time, 'Maintenance' AS Busy_Type
FROM Maintenance_Blocks m
JOIN Courts co ON co.Court_ID = m.Court_ID
WHERE m.End_Time > NOW()
  AND m.Archived_At IS NULL;

-- A7) Finansal hareketler: her ödeme (+) ve her iade (-) bir satır (BR-19)
CREATE OR REPLACE VIEW v_finance_events AS
SELECT DATE(p.Paid_At) AS Event_Date, 'Payment' AS Event_Type,
       t.Grand_Total AS Gross, t.Tax_Amount AS Tax
FROM Payments p
JOIN v_invoice_totals t ON t.Invoice_ID = p.Invoice_ID
UNION ALL
SELECT DATE(f.Refunded_At), 'Refund',
       -t.Grand_Total, -t.Tax_Amount
FROM Refunds f
JOIN Payments p         ON p.Payment_ID = f.Payment_ID
JOIN v_invoice_totals t ON t.Invoice_ID = p.Invoice_ID;

-- A8) Günlük finansal rapor (BR-19)
CREATE OR REPLACE VIEW v_finance_daily AS
SELECT
  Event_Date,
  SUM(CASE WHEN Event_Type = 'Payment' THEN Gross ELSE 0 END)  AS Collected,
  SUM(CASE WHEN Event_Type = 'Refund'  THEN -Gross ELSE 0 END) AS Refunded,
  SUM(Gross)                                                    AS Net_Collected,
  SUM(Tax)                                                      AS Net_Tax
FROM v_finance_events
GROUP BY Event_Date;

-- A9) Aylık finansal rapor (BR-19); yıllık rapor bunun üzerinden YEAR() ile alınır
CREATE OR REPLACE VIEW v_finance_monthly AS
SELECT
  DATE_FORMAT(Event_Date, '%Y-%m')                              AS Month,
  SUM(CASE WHEN Event_Type = 'Payment' THEN Gross ELSE 0 END)  AS Collected,
  SUM(CASE WHEN Event_Type = 'Refund'  THEN -Gross ELSE 0 END) AS Refunded,
  SUM(Gross)                                                    AS Net_Collected,
  SUM(Tax)                                                      AS Net_Tax
FROM v_finance_events
GROUP BY DATE_FORMAT(Event_Date, '%Y-%m');

-- A10) Bakım listesi, arşivlenenler dahil; kişisel veri yok (BR-13). Manager ve Reception ekranları
CREATE OR REPLACE VIEW v_maintenance_list AS
SELECT
  m.Block_ID,
  m.Court_ID,
  co.Court_Name,
  r.Reason_Name,
  m.Start_Time,
  m.End_Time,
  CONCAT(s.First_Name, ' ', s.Last_Name) AS Created_By_Name,
  m.Created_At,
  m.Archived_At
FROM Maintenance_Blocks m
JOIN Courts co              ON co.Court_ID = m.Court_ID
JOIN Maintenance_Reasons r  ON r.Reason_ID = m.Reason_ID
JOIN Staff s                ON s.Staff_ID  = m.Created_By;

-- A11) Check-in bilgisi (v_reservation_status'ta yok; resepsiyon "geldi mi?" diye bakar, BR-07)
CREATE OR REPLACE VIEW v_checkin_status AS
SELECT Reservation_ID, Checked_In_At, Checked_In_By
FROM Reservations;

-- A12) Personel listesi, şifre hash'i olmadan (Manager ekranı, BR-15, BR-17)
CREATE OR REPLACE VIEW v_staff_list AS
SELECT Staff_ID, First_Name, Last_Name, Email, Role, Is_Active
FROM Staff;

-- =========================================
-- BÖLÜM B: TRIGGER'LAR (otomatik kurallar)
-- Hata mesajları SQLSTATE '45000' ile verilir (MySQL hata kodu 1644).
-- Ayraç olarak #$ kullanılır: Workbench 26 '$$' işaretini sunucuya da gönderiyor;
-- '#' MySQL'de yorum başlattığı için '#$' sunucuya gitse bile zararsızdır.
-- =========================================
DELIMITER #$

-- B1) Yeni müşteri en az 16 yaşında olmalı (BR-04)
DROP TRIGGER IF EXISTS trg_customers_bi #$
CREATE TRIGGER trg_customers_bi
BEFORE INSERT ON Customers
FOR EACH ROW
BEGIN
  IF NEW.Date_of_Birth > CURDATE() - INTERVAL 16 YEAR THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Kayıt için en az 16 yaşında olmak gerekir (BR-04).';
  END IF;
END #$

-- B2) Müşteri güncellenirken: 16 yaş kuralı ve gelecekte aktif rezervasyonu olan pasif yapılamaz (BR-04, BR-16)
DROP TRIGGER IF EXISTS trg_customers_bu #$
CREATE TRIGGER trg_customers_bu
BEFORE UPDATE ON Customers
FOR EACH ROW
BEGIN
  IF NEW.Date_of_Birth > CURDATE() - INTERVAL 16 YEAR THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Müşteri en az 16 yaşında olmalıdır (BR-04).';
  END IF;

  IF OLD.Is_Active = TRUE AND NEW.Is_Active = FALSE AND EXISTS (
       SELECT 1
       FROM Reservations r
       WHERE r.End_Time > NOW()
         AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
         AND (r.Customer_ID = NEW.Customer_ID
              OR EXISTS (SELECT 1 FROM Reservation_Participants p
                         WHERE p.Reservation_ID = r.Reservation_ID
                           AND p.Customer_ID = NEW.Customer_ID))
     ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Gelecekte aktif rezervasyonu olan müşteri pasif yapılamaz (BR-16).';
  END IF;
END #$

DELIMITER ;

DELIMITER #$

-- B3) Yeni rezervasyon kontrolleri (BR-01, BR-03, BR-04, BR-07, BR-12)
DROP TRIGGER IF EXISTS trg_reservations_bi #$
CREATE TRIGGER trg_reservations_bi
BEFORE INSERT ON Reservations
FOR EACH ROW
BEGIN
  -- 1) İleri bir tarihe yapılmalı (BR-03)
  IF NEW.Start_Time <= NOW() THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Rezervasyon ileri bir tarihe yapılmalıdır (BR-03).';
  END IF;

  -- 2) Yeni rezervasyon check-in'li olarak eklenemez (BR-07)
  IF NEW.Checked_In_At IS NOT NULL OR NEW.Checked_In_By IS NOT NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Yeni rezervasyon check-in bilgisiyle eklenemez (BR-07).';
  END IF;

  -- 3) Müşteri aktif olmalı (BR-04)
  IF (SELECT Is_Active FROM Customers WHERE Customer_ID = NEW.Customer_ID) = FALSE THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Pasif müşteri rezervasyon yapamaz (BR-04).';
  END IF;

  -- 4) Kort açık olmalı (BR-12)
  IF (SELECT Status FROM Courts WHERE Court_ID = NEW.Court_ID) = 'Closed' THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Kapalı korta rezervasyon yapılamaz (BR-12).';
  END IF;

  -- 5) Aynı kortta çakışan aktif rezervasyon olamaz (BR-01)
  IF EXISTS (
       SELECT 1 FROM Reservations r
       WHERE r.Court_ID = NEW.Court_ID
         AND r.Start_Time < NEW.End_Time
         AND NEW.Start_Time < r.End_Time
         AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
     ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Bu kort seçilen saatte dolu (BR-01).';
  END IF;

  -- 6) Aktif bakım bloğuyla çakışamaz (BR-01)
  IF EXISTS (
       SELECT 1 FROM Maintenance_Blocks m
       WHERE m.Court_ID = NEW.Court_ID
         AND m.Archived_At IS NULL
         AND m.Start_Time < NEW.End_Time
         AND NEW.Start_Time < m.End_Time
     ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Kort seçilen saatte bakımda (BR-01).';
  END IF;

  -- 7) Müşteri aynı saatte başka bir aktif rezervasyonda olamaz (BR-01)
  IF EXISTS (
       SELECT 1 FROM Reservations r
       WHERE r.Start_Time < NEW.End_Time
         AND NEW.Start_Time < r.End_Time
         AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
         AND (r.Customer_ID = NEW.Customer_ID
              OR EXISTS (SELECT 1 FROM Reservation_Participants p
                         WHERE p.Reservation_ID = r.Reservation_ID
                           AND p.Customer_ID = NEW.Customer_ID))
     ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Müşterinin bu saatte başka bir rezervasyonu var (BR-01).';
  END IF;
END #$

-- B4) Rezervasyon değiştirilemez; sadece bir kez check-in eklenebilir (BR-07, BR-09)
DROP TRIGGER IF EXISTS trg_reservations_bu #$
CREATE TRIGGER trg_reservations_bu
BEFORE UPDATE ON Reservations
FOR EACH ROW
BEGIN
  -- 1) Rezervasyon bilgileri değiştirilemez (BR-09)
  IF NOT (NEW.Customer_ID <=> OLD.Customer_ID)
     OR NOT (NEW.Court_ID   <=> OLD.Court_ID)
     OR NOT (NEW.Start_Time <=> OLD.Start_Time)
     OR NOT (NEW.End_Time   <=> OLD.End_Time)
     OR NOT (NEW.Created_At <=> OLD.Created_At) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Rezervasyon değiştirilemez; iptal edip yenisi yapılmalıdır (BR-09).';
  END IF;

  -- 2) Check-in bir kez yapılır, sonradan değiştirilemez (BR-07)
  IF OLD.Checked_In_At IS NOT NULL
     AND (NOT (NEW.Checked_In_At <=> OLD.Checked_In_At)
          OR NOT (NEW.Checked_In_By <=> OLD.Checked_In_By)) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Check-in bilgisi değiştirilemez (BR-07).';
  END IF;

  -- 3) Yeni check-in kontrolleri (BR-07)
  IF OLD.Checked_In_At IS NULL AND NEW.Checked_In_At IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM Staff
                   WHERE Staff_ID = NEW.Checked_In_By
                     AND Role = 'Reception' AND Is_Active = TRUE) THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Check-in''i sadece aktif Reception personeli yapabilir (BR-07).';
    END IF;
    IF EXISTS (SELECT 1 FROM Cancellations WHERE Reservation_ID = NEW.Reservation_ID) THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'İptal edilmiş rezervasyona check-in yapılamaz (BR-07).';
    END IF;
    IF NEW.Checked_In_At < NEW.Start_Time - INTERVAL 15 MINUTE
       OR NEW.Checked_In_At > NEW.End_Time
       OR NEW.Checked_In_At > NOW() THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Check-in başlangıçtan 15 dk önce ile bitiş arasında yapılabilir (BR-07).';
    END IF;
  END IF;
END #$

-- B5) Rezervasyon silinemez (BR-16)
DROP TRIGGER IF EXISTS trg_reservations_bd #$
CREATE TRIGGER trg_reservations_bd
BEFORE DELETE ON Reservations
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Rezervasyon silinemez; iptal edilmelidir (BR-16).';
END #$

DELIMITER ;

DELIMITER #$

-- B6) Katılımcı kontrolleri (BR-01, BR-04, BR-09)
DROP TRIGGER IF EXISTS trg_participants_bi #$
CREATE TRIGGER trg_participants_bi
BEFORE INSERT ON Reservation_Participants
FOR EACH ROW
BEGIN
  DECLARE v_owner INT UNSIGNED;
  DECLARE v_start DATETIME;
  DECLARE v_end   DATETIME;

  SELECT Customer_ID, Start_Time, End_Time INTO v_owner, v_start, v_end
  FROM Reservations WHERE Reservation_ID = NEW.Reservation_ID;

  -- 1) Fatura kesildikten sonra katılımcı eklenemez (BR-04, BR-09)
  IF EXISTS (SELECT 1 FROM Invoices WHERE Reservation_ID = NEW.Reservation_ID) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Fatura kesildikten sonra katılımcı eklenemez (BR-09).';
  END IF;

  -- 2) Rezervasyonu yapan kendini katılımcı ekleyemez (BR-04)
  IF NEW.Customer_ID = v_owner THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Rezervasyonu yapan kişi kendini katılımcı olarak ekleyemez (BR-04).';
  END IF;

  -- 3) En fazla 3 katılımcı (BR-04)
  IF (SELECT COUNT(*) FROM Reservation_Participants
      WHERE Reservation_ID = NEW.Reservation_ID) >= 3 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Bir rezervasyona en fazla 3 katılımcı eklenebilir (BR-04).';
  END IF;

  -- 4) Katılımcı aktif üye olmalı (BR-04)
  IF (SELECT Is_Active FROM Customers WHERE Customer_ID = NEW.Customer_ID) = FALSE THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Pasif üye katılımcı olarak eklenemez (BR-04).';
  END IF;

  -- 5) Katılımcı aynı saatte başka bir aktif rezervasyonda olamaz (BR-01)
  IF EXISTS (
       SELECT 1 FROM Reservations r
       WHERE r.Reservation_ID <> NEW.Reservation_ID
         AND r.Start_Time < v_end
         AND v_start < r.End_Time
         AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)
         AND (r.Customer_ID = NEW.Customer_ID
              OR EXISTS (SELECT 1 FROM Reservation_Participants p
                         WHERE p.Reservation_ID = r.Reservation_ID
                           AND p.Customer_ID = NEW.Customer_ID))
     ) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Katılımcının bu saatte başka bir rezervasyonu var (BR-01).';
  END IF;
END #$

DROP TRIGGER IF EXISTS trg_participants_bu #$
CREATE TRIGGER trg_participants_bu
BEFORE UPDATE ON Reservation_Participants
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Katılımcılar sonradan değiştirilemez (BR-04, BR-09).';
END #$

DROP TRIGGER IF EXISTS trg_participants_bd #$
CREATE TRIGGER trg_participants_bd
BEFORE DELETE ON Reservation_Participants
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Katılımcılar sonradan silinemez (BR-04, BR-09).';
END #$

-- B7) İptal kontrolleri (BR-05, BR-16)
DROP TRIGGER IF EXISTS trg_cancellations_bi #$
CREATE TRIGGER trg_cancellations_bi
BEFORE INSERT ON Cancellations
FOR EACH ROW
BEGIN
  DECLARE v_start DATETIME;
  SELECT Start_Time INTO v_start FROM Reservations WHERE Reservation_ID = NEW.Reservation_ID;

  -- 1) Sadece başlamamış rezervasyon iptal edilir (BR-05)
  IF v_start <= NEW.Cancelled_At THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Başlamış ya da geçmiş rezervasyon iptal edilemez (BR-05).';
  END IF;

  -- 2) Müşteri en geç 24 saat önce iptal eder (BR-05)
  IF NEW.Cancel_Reason = 'Customer Request'
     AND NEW.Cancelled_At > v_start - INTERVAL 24 HOUR THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Müşteri iptali en geç 24 saat önce yapılabilir (BR-05).';
  END IF;

  -- 3) Tesis iptalini sadece aktif Manager yapar (BR-05)
  IF NEW.Cancel_Reason <> 'Customer Request' AND NOT EXISTS (
       SELECT 1 FROM Staff
       WHERE Staff_ID = NEW.Cancelled_By AND Role = 'Manager' AND Is_Active = TRUE) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Tesis iptalini sadece aktif Manager yapabilir (BR-05).';
  END IF;
END #$

DROP TRIGGER IF EXISTS trg_cancellations_bu #$
CREATE TRIGGER trg_cancellations_bu
BEFORE UPDATE ON Cancellations
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'İptal kaydı değiştirilemez (BR-16).';
END #$

DROP TRIGGER IF EXISTS trg_cancellations_bd #$
CREATE TRIGGER trg_cancellations_bd
BEFORE DELETE ON Cancellations
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'İptal kaydı silinemez (BR-16).';
END #$

-- B8) Fatura ve ödeme kontrolleri (BR-08, BR-09, BR-16)
DROP TRIGGER IF EXISTS trg_invoices_bu #$
CREATE TRIGGER trg_invoices_bu
BEFORE UPDATE ON Invoices
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Fatura değiştirilemez (BR-09).';
END #$

DROP TRIGGER IF EXISTS trg_invoices_bd #$
CREATE TRIGGER trg_invoices_bd
BEFORE DELETE ON Invoices
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Fatura silinemez (BR-16).';
END #$

DROP TRIGGER IF EXISTS trg_payments_bi #$
CREATE TRIGGER trg_payments_bi
BEFORE INSERT ON Payments
FOR EACH ROW
BEGIN
  -- Tesiste ödemeyi sadece aktif Reception alır (BR-08)
  IF NEW.Payment_Channel = 'Desk' AND NOT EXISTS (
       SELECT 1 FROM Staff
       WHERE Staff_ID = NEW.Received_By AND Role = 'Reception' AND Is_Active = TRUE) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Tesiste ödemeyi sadece aktif Reception personeli alabilir (BR-08).';
  END IF;
END #$

DROP TRIGGER IF EXISTS trg_payments_bu #$
CREATE TRIGGER trg_payments_bu
BEFORE UPDATE ON Payments
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Ödeme değiştirilemez (BR-16).';
END #$

DROP TRIGGER IF EXISTS trg_payments_bd #$
CREATE TRIGGER trg_payments_bd
BEFORE DELETE ON Payments
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Ödeme silinemez (BR-16).';
END #$

-- B9) İade kontrolleri (BR-07, BR-11, BR-16)
DROP TRIGGER IF EXISTS trg_refunds_bi #$
CREATE TRIGGER trg_refunds_bi
BEFORE INSERT ON Refunds
FOR EACH ROW
BEGIN
  DECLARE v_paid_at      DATETIME;
  DECLARE v_cancelled_at DATETIME;

  SELECT p.Paid_At, c.Cancelled_At INTO v_paid_at, v_cancelled_at
  FROM Payments p
  JOIN Invoices i           ON i.Invoice_ID = p.Invoice_ID
  LEFT JOIN Cancellations c ON c.Reservation_ID = i.Reservation_ID
  WHERE p.Payment_ID = NEW.Payment_ID;

  -- 1) İadeyi sadece aktif Accounting onaylar (BR-11)
  IF NOT EXISTS (SELECT 1 FROM Staff
                 WHERE Staff_ID = NEW.Refunded_By AND Role = 'Accounting' AND Is_Active = TRUE) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'İadeyi sadece aktif Accounting personeli onaylayabilir (BR-11).';
  END IF;

  -- 2) Sadece iptal edilmiş rezervasyon iade edilir; No_Show iade almaz (BR-07, BR-11)
  IF v_cancelled_at IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Sadece iptal edilmiş rezervasyonun ödemesi iade edilebilir (BR-11).';
  END IF;

  -- 3) İade zamanı ödemeden ve iptalden önce olamaz (BR-11)
  IF NEW.Refunded_At < v_paid_at OR NEW.Refunded_At < v_cancelled_at THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'İade zamanı ödemeden ve iptalden önce olamaz (BR-11).';
  END IF;
END #$

DROP TRIGGER IF EXISTS trg_refunds_bu #$
CREATE TRIGGER trg_refunds_bu
BEFORE UPDATE ON Refunds
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'İade kaydı değiştirilemez (BR-16).';
END #$

DROP TRIGGER IF EXISTS trg_refunds_bd #$
CREATE TRIGGER trg_refunds_bd
BEFORE DELETE ON Refunds
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'İade kaydı silinemez (BR-16).';
END #$

-- B10) Bakım kontrolleri (BR-01, BR-06, BR-13, BR-16)
DROP TRIGGER IF EXISTS trg_maintenance_bi #$
CREATE TRIGGER trg_maintenance_bi
BEFORE INSERT ON Maintenance_Blocks
FOR EACH ROW
BEGIN
  -- 1) Sadece aktif Manager oluşturur (BR-13)
  IF NOT EXISTS (SELECT 1 FROM Staff
                 WHERE Staff_ID = NEW.Created_By AND Role = 'Manager' AND Is_Active = TRUE) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Bakımı sadece aktif Manager oluşturabilir (BR-13).';
  END IF;

  -- 2) Sebep aktif olmalı (BR-13)
  IF (SELECT Is_Active FROM Maintenance_Reasons WHERE Reason_ID = NEW.Reason_ID) = FALSE THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Pasif bir bakım sebebi seçilemez (BR-13).';
  END IF;

  -- 3) Yeni bakım arşivlenmiş olarak eklenemez, geçmişe eklenemez (BR-13)
  IF NEW.Archived_By IS NOT NULL OR NEW.Archived_At IS NOT NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Yeni bakım arşivlenmiş olarak eklenemez (BR-13).';
  END IF;
  IF NEW.End_Time <= NOW() THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Geçmiş bir zamana bakım eklenemez (BR-13).';
  END IF;

  -- 4) Aynı kortta başka bir aktif bakımla çakışamaz (BR-13)
  IF EXISTS (SELECT 1 FROM Maintenance_Blocks m
             WHERE m.Court_ID = NEW.Court_ID AND m.Archived_At IS NULL
               AND m.Start_Time < NEW.End_Time AND NEW.Start_Time < m.End_Time) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Bu kortta aynı saatte başka bir bakım var (BR-13).';
  END IF;

  -- 5) Aktif rezervasyonla çakışamaz; önce 'Maintenance' iptali gerekir (BR-06)
  IF EXISTS (SELECT 1 FROM Reservations r
             WHERE r.Court_ID = NEW.Court_ID
               AND r.Start_Time < NEW.End_Time AND NEW.Start_Time < r.End_Time
               AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Bakım saatinde aktif rezervasyon var; önce iptal edilmelidir (BR-06).';
  END IF;
END #$

DROP TRIGGER IF EXISTS trg_maintenance_bu #$
CREATE TRIGGER trg_maintenance_bu
BEFORE UPDATE ON Maintenance_Blocks
FOR EACH ROW
BEGIN
  -- 1) Bakım düzenlenemez (BR-13)
  IF NOT (NEW.Court_ID   <=> OLD.Court_ID)
     OR NOT (NEW.Reason_ID  <=> OLD.Reason_ID)
     OR NOT (NEW.Start_Time <=> OLD.Start_Time)
     OR NOT (NEW.End_Time   <=> OLD.End_Time)
     OR NOT (NEW.Created_By <=> OLD.Created_By)
     OR NOT (NEW.Created_At <=> OLD.Created_At) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Bakım düzenlenemez; arşivlenip yenisi oluşturulmalıdır (BR-13).';
  END IF;

  -- 2) Bir kez arşivlenir (BR-13)
  IF OLD.Archived_At IS NOT NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Arşivlenmiş bakım değiştirilemez (BR-13).';
  END IF;

  -- 3) Arşivlemeyi sadece aktif Manager yapar (BR-13)
  IF NEW.Archived_At IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM Staff
       WHERE Staff_ID = NEW.Archived_By AND Role = 'Manager' AND Is_Active = TRUE) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Bakımı sadece aktif Manager arşivleyebilir (BR-13).';
  END IF;
END #$

DROP TRIGGER IF EXISTS trg_maintenance_bd #$
CREATE TRIGGER trg_maintenance_bd
BEFORE DELETE ON Maintenance_Blocks
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Bakım silinemez; arşivlenmelidir (BR-13, BR-16).';
END #$

-- B11) Son aktif Manager korunur (BR-15)
DROP TRIGGER IF EXISTS trg_staff_bu #$
CREATE TRIGGER trg_staff_bu
BEFORE UPDATE ON Staff
FOR EACH ROW
BEGIN
  IF OLD.Role = 'Manager' AND OLD.Is_Active = TRUE
     AND (NEW.Role <> 'Manager' OR NEW.Is_Active = FALSE)
     AND (SELECT COUNT(*) FROM Staff
          WHERE Role = 'Manager' AND Is_Active = TRUE AND Staff_ID <> OLD.Staff_ID) = 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Sistemde en az bir aktif Manager kalmalıdır (BR-15).';
  END IF;
END #$

-- B12) Gelecekte aktif rezervasyonu olan kort kapatılamaz (BR-12)
DROP TRIGGER IF EXISTS trg_courts_bu #$
CREATE TRIGGER trg_courts_bu
BEFORE UPDATE ON Courts
FOR EACH ROW
BEGIN
  IF OLD.Status = 'Active' AND NEW.Status = 'Closed' AND EXISTS (
       SELECT 1 FROM Reservations r
       WHERE r.Court_ID = NEW.Court_ID
         AND r.End_Time > NOW()
         AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations)) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Gelecekte aktif rezervasyonu olan kort kapatılamaz (BR-12).';
  END IF;
END #$

-- B13) Ana kayıtlar silinemez; pasif yapılır (BR-16)
DROP TRIGGER IF EXISTS trg_customers_bd #$
CREATE TRIGGER trg_customers_bd BEFORE DELETE ON Customers FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Müşteri silinemez; pasif yapılır ya da anonimleştirilir (BR-16, BR-17).';
END #$

DROP TRIGGER IF EXISTS trg_staff_bd #$
CREATE TRIGGER trg_staff_bd BEFORE DELETE ON Staff FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Personel silinemez; pasif yapılır (BR-16).';
END #$

DROP TRIGGER IF EXISTS trg_courts_bd #$
CREATE TRIGGER trg_courts_bd BEFORE DELETE ON Courts FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Kort silinemez; kapatılır (BR-16).';
END #$

-- Bakım sebebi için silme trigger'ı YOK (bilinçli tercih):
--   * Hiç kullanılmamış sebep gerçekten silinebilir (geçmişi yok, kaybolan bilgi yok).
--   * Bir bakım kaydında kullanılmış sebebi silmeye çalışınca FK (fk_mb_reason, ON DELETE RESTRICT)
--     MySQL Error 1451 verir; uygulama "pasif yap" uyarısı gösterir (BR-13, BR-16).
DROP TRIGGER IF EXISTS trg_reasons_bd #$

DELIMITER ;

-- =========================================
-- BÖLÜM C: STORED PROCEDURE'LER (işi yapan paketler)
-- Kuralları trigger'lar kontrol eder; procedure'ler adımları birleştirir.
-- Birden fazla adımı olanlar (C1, C5) tek transaction içinde çalışır:
-- bir adım hata verirse ROLLBACK ile hepsi geri alınır.
-- =========================================
DELIMITER #$

-- C1) Rezervasyon + katılımcılar + fatura + ödeme, tek transaction (BR-01, BR-02, BR-04, BR-08, BR-09, BR-10)
-- Katılımcılar virgülle ayrılmış Customer_ID listesi: '4,6' ya da '' (katılımcısız)
DROP PROCEDURE IF EXISTS sp_book_and_pay #$
CREATE PROCEDURE sp_book_and_pay(
  IN  p_customer_id    INT UNSIGNED,
  IN  p_court_id       INT UNSIGNED,
  IN  p_start          DATETIME,
  IN  p_hours          TINYINT UNSIGNED,
  IN  p_participants   VARCHAR(100),
  IN  p_channel        VARCHAR(10),
  IN  p_method         VARCHAR(10),
  IN  p_received_by    INT UNSIGNED,
  OUT p_reservation_id INT UNSIGNED,
  OUT p_invoice_number CHAR(10))
BEGIN
  DECLARE v_price DECIMAL(8,2);
  DECLARE v_next  INT UNSIGNED;
  DECLARE v_list  VARCHAR(100);
  DECLARE v_part  INT UNSIGNED;

  -- Herhangi bir hata: her şeyi geri al, hatayı çağırana ilet
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  -- 1) Kortu kilitle ve bugünkü fiyatını oku (aynı korta eşzamanlı rezervasyon sırayla işlenir)
  SELECT Price_Per_Person_Hour INTO v_price
  FROM Courts WHERE Court_ID = p_court_id
  FOR UPDATE;
  IF v_price IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Kort bulunamadı.';
  END IF;

  -- 2) Rezervasyon (çakışma, ileri tarih, kapalı kort: trigger kontrol eder)
  INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
  VALUES (p_customer_id, p_court_id, p_start, p_start + INTERVAL p_hours HOUR);
  SET p_reservation_id = LAST_INSERT_ID();

  -- 3) Katılımcılar: listeyi virgülden ayırıp tek tek ekle (en fazla 3, aktif, çakışmasız: trigger)
  SET v_list = TRIM(COALESCE(p_participants, ''));
  WHILE v_list <> '' DO
    SET v_part = CAST(TRIM(SUBSTRING_INDEX(v_list, ',', 1)) AS UNSIGNED);
    INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID)
    VALUES (p_reservation_id, v_part);
    IF LOCATE(',', v_list) > 0 THEN
      SET v_list = TRIM(SUBSTRING(v_list, LOCATE(',', v_list) + 1));
    ELSE
      SET v_list = '';
    END IF;
  END WHILE;

  -- 4) Boşluksuz fatura numarası: sayaç satırını kilitle, bir artır
  SELECT Last_Number + 1 INTO v_next
  FROM Document_Sequences WHERE Seq_Name = 'INVOICE'
  FOR UPDATE;
  UPDATE Document_Sequences SET Last_Number = v_next WHERE Seq_Name = 'INVOICE';
  SET p_invoice_number = CONCAT('INV-', LPAD(v_next, 6, '0'));

  -- 5) Fatura: fiyatın o anki kopyası (snapshot), KDV oranı varsayılan 0.20
  INSERT INTO Invoices (Invoice_Number, Reservation_ID, Price_Per_Person_Hour)
  VALUES (p_invoice_number, p_reservation_id, v_price);

  -- 6) Ödeme (Desk ise aktif Reception: trigger; Online ise Card: CHECK)
  INSERT INTO Payments (Invoice_ID, Payment_Channel, Payment_Method, Received_By)
  VALUES (LAST_INSERT_ID(), p_channel, p_method, p_received_by);

  COMMIT;
END #$

-- C2) İptal (BR-05). Müşteri iptali: p_customer_id dolu, p_staff_id NULL.
--     Tesis iptali ('Maintenance' / 'Facility Decision'): p_customer_id NULL, p_staff_id = Manager.
DROP PROCEDURE IF EXISTS sp_cancel_reservation #$
CREATE PROCEDURE sp_cancel_reservation(
  IN p_reservation_id INT UNSIGNED,
  IN p_reason         VARCHAR(20),
  IN p_customer_id    INT UNSIGNED,
  IN p_staff_id       INT UNSIGNED)
BEGIN
  DECLARE v_owner INT UNSIGNED;

  SELECT Customer_ID INTO v_owner FROM Reservations WHERE Reservation_ID = p_reservation_id;
  IF v_owner IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Rezervasyon bulunamadı.';
  END IF;
  IF EXISTS (SELECT 1 FROM Cancellations WHERE Reservation_ID = p_reservation_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Rezervasyon zaten iptal edilmiş (BR-05).';
  END IF;
  -- Müşteri sadece kendi yaptığı rezervasyonu iptal edebilir (katılımcı edemez)
  IF p_reason = 'Customer Request' AND NOT (p_customer_id <=> v_owner) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Müşteri sadece kendi yaptığı rezervasyonu iptal edebilir (BR-05).';
  END IF;

  -- 24 saat kuralı, başlamamış olma, Manager şartı: trigger kontrol eder
  INSERT INTO Cancellations (Reservation_ID, Cancel_Reason, Cancelled_By)
  VALUES (p_reservation_id, p_reason, p_staff_id);
END #$

-- C3) Check-in (BR-07). Zaman otomatik NOW().
DROP PROCEDURE IF EXISTS sp_check_in #$
CREATE PROCEDURE sp_check_in(
  IN p_reservation_id INT UNSIGNED,
  IN p_staff_id       INT UNSIGNED)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Reservations WHERE Reservation_ID = p_reservation_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Rezervasyon bulunamadı.';
  END IF;

  -- Reception rolü, 15 dk penceresi, iptal kontrolü: trigger
  UPDATE Reservations
  SET Checked_In_At = NOW(),
      Checked_In_By = p_staff_id
  WHERE Reservation_ID = p_reservation_id;
END #$

-- C4) İade (BR-11)
DROP PROCEDURE IF EXISTS sp_refund #$
CREATE PROCEDURE sp_refund(
  IN p_payment_id INT UNSIGNED,
  IN p_staff_id   INT UNSIGNED)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Payments WHERE Payment_ID = p_payment_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ödeme bulunamadı.';
  END IF;
  IF EXISTS (SELECT 1 FROM Refunds WHERE Payment_ID = p_payment_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bu ödeme zaten iade edilmiş (BR-11).';
  END IF;

  -- Accounting rolü, iptal edilmiş olma, zaman sırası: trigger
  INSERT INTO Refunds (Payment_ID, Refunded_By)
  VALUES (p_payment_id, p_staff_id);
END #$

-- C5) Bakım oluştur: çakışan aktif rezervasyonları 'Maintenance' ile iptal et, sonra bloğu ekle (BR-06, BR-13)
DROP PROCEDURE IF EXISTS sp_create_maintenance #$
CREATE PROCEDURE sp_create_maintenance(
  IN  p_court_id        INT UNSIGNED,
  IN  p_reason_id       INT UNSIGNED,
  IN  p_start           DATETIME,
  IN  p_end             DATETIME,
  IN  p_staff_id        INT UNSIGNED,
  OUT p_block_id        INT UNSIGNED,
  OUT p_cancelled_count INT)
BEGIN
  DECLARE v_court INT UNSIGNED;

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  -- 1) Kortu kilitle: bu sırada o korta yeni rezervasyon giremez
  SELECT Court_ID INTO v_court FROM Courts WHERE Court_ID = p_court_id FOR UPDATE;
  IF v_court IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Kort bulunamadı.';
  END IF;

  -- 2) Çakışan aktif rezervasyonları tesis iptali olarak iptal et (Manager şartı: trigger)
  INSERT INTO Cancellations (Reservation_ID, Cancel_Reason, Cancelled_By)
  SELECT r.Reservation_ID, 'Maintenance', p_staff_id
  FROM Reservations r
  WHERE r.Court_ID = p_court_id
    AND r.Start_Time < p_end
    AND p_start < r.End_Time
    AND r.Reservation_ID NOT IN (SELECT Reservation_ID FROM Cancellations);
  SET p_cancelled_count = ROW_COUNT();

  -- 3) Bakım bloğu (Manager, aktif sebep, ileri zaman, bakım çakışması: trigger)
  INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By)
  VALUES (p_court_id, p_reason_id, p_start, p_end, p_staff_id);
  SET p_block_id = LAST_INSERT_ID();

  COMMIT;
END #$

-- C6) Bakımı arşivle (BR-13). İptal edilen rezervasyonlar geri gelmez; iadeleri yapılır.
DROP PROCEDURE IF EXISTS sp_archive_maintenance #$
CREATE PROCEDURE sp_archive_maintenance(
  IN p_block_id INT UNSIGNED,
  IN p_staff_id INT UNSIGNED)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Maintenance_Blocks WHERE Block_ID = p_block_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bakım bloğu bulunamadı.';
  END IF;

  -- Manager şartı, bir kez arşivleme: trigger
  UPDATE Maintenance_Blocks
  SET Archived_By = p_staff_id,
      Archived_At = NOW()
  WHERE Block_ID = p_block_id;
END #$

-- C7) KVKK anonimleştirme (BR-17). Customer_ID değişmez; faturalar ve geçmiş korunur.
DROP PROCEDURE IF EXISTS sp_anonymize_customer #$
CREATE PROCEDURE sp_anonymize_customer(
  IN p_customer_id INT UNSIGNED,
  IN p_staff_id    INT UNSIGNED)
BEGIN
  -- Bu iş için trigger yok; Manager kontrolü burada
  IF NOT EXISTS (SELECT 1 FROM Staff
                 WHERE Staff_ID = p_staff_id AND Role = 'Manager' AND Is_Active = TRUE) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Anonimleştirmeyi sadece aktif Manager yapabilir (BR-17).';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM Customers WHERE Customer_ID = p_customer_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Müşteri bulunamadı.';
  END IF;
  IF EXISTS (SELECT 1 FROM Customers
             WHERE Customer_ID = p_customer_id AND Phone LIKE 'ANON%') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Müşteri zaten anonimleştirilmiş (BR-17).';
  END IF;

  -- Gelecekte aktif rezervasyonu varsa pasif yapılamaz: trigger (trg_customers_bu)
  UPDATE Customers
  SET First_Name    = 'Anonymized',
      Last_Name     = 'Anonymized',
      Email         = CONCAT('anon_', p_customer_id, '@deleted.local'),
      Phone         = CONCAT('ANON', p_customer_id),
      Date_of_Birth = '1900-01-01',
      Password_Hash = REPEAT('*', 60),   -- bcrypt formatında değil: hiçbir şifre eşleşmez
      Is_Active     = FALSE
  WHERE Customer_ID = p_customer_id;
END #$


-- =========================================
-- C8-C16: Web uygulamasının müşteri tarafı (role_app) için kurallı kapılar.
-- role_app hiçbir tabloya doğrudan erişemez; üye olma, giriş, kendi rezervasyonlarını
-- görme ve profil işlemleri bu procedure'lerle yapılır (BR-04, BR-14, BR-17).
-- =========================================

-- C8) Üye ol (BR-04: 16 yaş trigger'da; aynı e-posta/telefon UNIQUE -> 1062; format CHECK -> 3819)
DROP PROCEDURE IF EXISTS sp_register_customer #$
CREATE PROCEDURE sp_register_customer(
  IN  p_first VARCHAR(50),
  IN  p_last  VARCHAR(50),
  IN  p_email VARCHAR(254),
  IN  p_phone VARCHAR(16),
  IN  p_dob   DATE,
  IN  p_hash  CHAR(60),
  OUT p_customer_id INT UNSIGNED)
BEGIN
  INSERT INTO Customers (First_Name, Last_Name, Email, Phone, Date_of_Birth, Password_Hash)
  VALUES (TRIM(p_first), TRIM(p_last), LOWER(TRIM(p_email)), TRIM(p_phone), p_dob, p_hash);
  SET p_customer_id = LAST_INSERT_ID();
END #$

-- C9) Giriş için müşteri bilgisi (şifreyi uygulama bcrypt ile karşılaştırır)
DROP PROCEDURE IF EXISTS sp_get_customer_login #$
CREATE PROCEDURE sp_get_customer_login(IN p_email VARCHAR(254))
BEGIN
  SELECT Customer_ID, First_Name, Last_Name, Password_Hash, Is_Active
  FROM Customers
  WHERE Email = LOWER(TRIM(p_email));
END #$

-- C10) Giriş için personel bilgisi (Role -> hangi panel ve hangi MySQL hesabı, BR-15)
DROP PROCEDURE IF EXISTS sp_get_staff_login #$
CREATE PROCEDURE sp_get_staff_login(IN p_email VARCHAR(254))
BEGIN
  SELECT Staff_ID, First_Name, Last_Name, Role, Password_Hash, Is_Active
  FROM Staff
  WHERE Email = LOWER(TRIM(p_email));
END #$

-- C11) Müşterinin kendi rezervasyonları (sahibi ya da katılımcı olduğu)
DROP PROCEDURE IF EXISTS sp_my_reservations #$
CREATE PROCEDURE sp_my_reservations(IN p_customer_id INT UNSIGNED)
BEGIN
  SELECT
    s.Reservation_ID,
    co.Court_Name,
    s.Start_Time,
    s.End_Time,
    s.Duration_Hours,
    s.Player_Count,
    s.Status,
    t.Invoice_Number,
    t.Grand_Total,
    ps.Payment_Status,
    (s.Customer_ID = p_customer_id) AS Is_Owner
  FROM v_reservation_status s
  JOIN Courts co                ON co.Court_ID       = s.Court_ID
  LEFT JOIN v_invoice_totals t  ON t.Reservation_ID  = s.Reservation_ID
  LEFT JOIN v_payment_status ps ON ps.Invoice_Number = t.Invoice_Number
  WHERE s.Customer_ID = p_customer_id
     OR s.Reservation_ID IN (SELECT Reservation_ID FROM Reservation_Participants
                             WHERE Customer_ID = p_customer_id)
  ORDER BY s.Start_Time DESC;
END #$

-- C12) Fatura detayı: sadece o rezervasyonun sahibi ya da katılımcısı görebilir (BR-10, BR-17)
DROP PROCEDURE IF EXISTS sp_my_invoice #$
CREATE PROCEDURE sp_my_invoice(IN p_customer_id INT UNSIGNED, IN p_reservation_id INT UNSIGNED)
BEGIN
  IF NOT EXISTS (
       SELECT 1 FROM Reservations
       WHERE Reservation_ID = p_reservation_id AND Customer_ID = p_customer_id
       UNION
       SELECT 1 FROM Reservation_Participants
       WHERE Reservation_ID = p_reservation_id AND Customer_ID = p_customer_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bu faturayı görüntüleme yetkin yok.';
  END IF;
  SELECT
    t.Invoice_Number, t.Issued_At, t.Price_Per_Person_Hour, t.Tax_Rate,
    t.Player_Count, t.Duration_Hours, t.Net_Amount, t.Tax_Amount, t.Grand_Total,
    s.Reservation_ID, s.Start_Time, s.End_Time, s.Status, co.Court_Name,
    ps.Payment_Channel, ps.Payment_Method, ps.Paid_At, ps.Payment_Status, ps.Refunded_At,
    (SELECT GROUP_CONCAT(CONCAT(c.First_Name, ' ', LEFT(c.Last_Name, 1), '.')
                         ORDER BY c.First_Name SEPARATOR ', ')
       FROM Customers c
      WHERE c.Customer_ID = s.Customer_ID
         OR c.Customer_ID IN (SELECT Customer_ID FROM Reservation_Participants
                              WHERE Reservation_ID = s.Reservation_ID)) AS Players
  FROM v_invoice_totals t
  JOIN v_reservation_status s   ON s.Reservation_ID  = t.Reservation_ID
  JOIN Courts co                ON co.Court_ID       = s.Court_ID
  LEFT JOIN v_payment_status ps ON ps.Invoice_Number = t.Invoice_Number
  WHERE t.Reservation_ID = p_reservation_id;
END #$

-- C13) Profil oku
DROP PROCEDURE IF EXISTS sp_get_customer_profile #$
CREATE PROCEDURE sp_get_customer_profile(IN p_customer_id INT UNSIGNED)
BEGIN
  SELECT Customer_ID, First_Name, Last_Name, Email, Phone, Date_of_Birth, Registered_At, Is_Active
  FROM Customers
  WHERE Customer_ID = p_customer_id;
END #$

-- C14) Profil güncelle (aynı e-posta/telefon -> 1062; format -> 3819)
DROP PROCEDURE IF EXISTS sp_update_customer #$
CREATE PROCEDURE sp_update_customer(
  IN p_customer_id INT UNSIGNED,
  IN p_first VARCHAR(50),
  IN p_last  VARCHAR(50),
  IN p_email VARCHAR(254),
  IN p_phone VARCHAR(16))
BEGIN
  UPDATE Customers
  SET First_Name = TRIM(p_first),
      Last_Name  = TRIM(p_last),
      Email      = LOWER(TRIM(p_email)),
      Phone      = TRIM(p_phone)
  WHERE Customer_ID = p_customer_id;
END #$

-- C15) Hesabı pasif yap (gelecekte aktif rezervasyonu varsa trigger engeller, BR-16)
DROP PROCEDURE IF EXISTS sp_deactivate_customer #$
CREATE PROCEDURE sp_deactivate_customer(IN p_customer_id INT UNSIGNED)
BEGIN
  UPDATE Customers SET Is_Active = FALSE WHERE Customer_ID = p_customer_id;
END #$

-- C16) Katılımcı eklemek için e-postadan müşteri bul (sadece ID ve kısa ad döner, BR-17)
DROP PROCEDURE IF EXISTS sp_find_customer_by_email #$
CREATE PROCEDURE sp_find_customer_by_email(
  IN  p_email VARCHAR(254),
  OUT p_customer_id INT UNSIGNED,
  OUT p_short_name  VARCHAR(60))
BEGIN
  SET p_customer_id = NULL, p_short_name = NULL;
  SELECT Customer_ID, CONCAT(First_Name, ' ', LEFT(Last_Name, 1), '.')
    INTO p_customer_id, p_short_name
  FROM Customers
  WHERE Email = LOWER(TRIM(p_email))
  LIMIT 1;
END #$

-- =========================================
-- C17-C25: Manager'ın ana kayıt yönetimi (BR-12, BR-13, BR-15).
-- BR-14 "tablolara doğrudan değişiklik yapılamaz": Manager da tabloya yazamaz,
-- kort / personel / bakım sebebi işlemlerini bu procedure'lerle yapar.
-- Kurallar yine trigger ve kısıtlarda: aynı ad -> 1062, fiyat <= 0 -> 3819,
-- ileri rezervasyonu olan kort kapatılamaz (BR-12), son aktif Manager korunur (BR-15).
-- =========================================

-- C17) Kort ekle
DROP PROCEDURE IF EXISTS sp_add_court #$
CREATE PROCEDURE sp_add_court(
  IN  p_name   VARCHAR(40),
  IN  p_price  DECIMAL(8,2),
  IN  p_status VARCHAR(10),
  OUT p_court_id INT UNSIGNED)
BEGIN
  INSERT INTO Courts (Court_Name, Price_Per_Person_Hour, Status)
  VALUES (TRIM(p_name), p_price, p_status);
  SET p_court_id = LAST_INSERT_ID();
END #$

-- C18) Kort adı ve fiyatı güncelle (eski faturalar etkilenmez, BR-09)
DROP PROCEDURE IF EXISTS sp_update_court #$
CREATE PROCEDURE sp_update_court(
  IN p_court_id INT UNSIGNED,
  IN p_name     VARCHAR(40),
  IN p_price    DECIMAL(8,2))
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Courts WHERE Court_ID = p_court_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Kort bulunamadı.';
  END IF;
  UPDATE Courts
  SET Court_Name = TRIM(p_name), Price_Per_Person_Hour = p_price
  WHERE Court_ID = p_court_id;
END #$

-- C19) Kortu kapat / aç (silme yok, BR-12, BR-16)
DROP PROCEDURE IF EXISTS sp_set_court_status #$
CREATE PROCEDURE sp_set_court_status(
  IN p_court_id INT UNSIGNED,
  IN p_status   VARCHAR(10))
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Courts WHERE Court_ID = p_court_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Kort bulunamadı.';
  END IF;
  UPDATE Courts SET Status = p_status WHERE Court_ID = p_court_id;
END #$

-- C20) Personel ekle (şifre uygulamada bcrypt ile hash'lenir, BR-15)
DROP PROCEDURE IF EXISTS sp_add_staff #$
CREATE PROCEDURE sp_add_staff(
  IN  p_first VARCHAR(50),
  IN  p_last  VARCHAR(50),
  IN  p_email VARCHAR(254),
  IN  p_role  VARCHAR(20),
  IN  p_hash  CHAR(60),
  OUT p_staff_id INT UNSIGNED)
BEGIN
  INSERT INTO Staff (First_Name, Last_Name, Email, Role, Password_Hash)
  VALUES (TRIM(p_first), TRIM(p_last), LOWER(TRIM(p_email)), p_role, p_hash);
  SET p_staff_id = LAST_INSERT_ID();
END #$

-- C21) Personel bilgisi ve rolü güncelle (son aktif Manager'ın rolü değişemez: trigger, BR-15)
DROP PROCEDURE IF EXISTS sp_update_staff #$
CREATE PROCEDURE sp_update_staff(
  IN p_staff_id INT UNSIGNED,
  IN p_first VARCHAR(50),
  IN p_last  VARCHAR(50),
  IN p_email VARCHAR(254),
  IN p_role  VARCHAR(20))
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Staff WHERE Staff_ID = p_staff_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Personel bulunamadı.';
  END IF;
  UPDATE Staff
  SET First_Name = TRIM(p_first), Last_Name = TRIM(p_last),
      Email = LOWER(TRIM(p_email)), Role = p_role
  WHERE Staff_ID = p_staff_id;
END #$

-- C22) Personeli pasif / aktif yap (silme yok, BR-15, BR-16)
DROP PROCEDURE IF EXISTS sp_set_staff_active #$
CREATE PROCEDURE sp_set_staff_active(
  IN p_staff_id INT UNSIGNED,
  IN p_active   BOOLEAN)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Staff WHERE Staff_ID = p_staff_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Personel bulunamadı.';
  END IF;
  UPDATE Staff SET Is_Active = p_active WHERE Staff_ID = p_staff_id;
END #$

-- C23) Bakım sebebi ekle (aynı ad -> 1062, BR-13)
DROP PROCEDURE IF EXISTS sp_add_reason #$
CREATE PROCEDURE sp_add_reason(
  IN  p_name VARCHAR(50),
  OUT p_reason_id INT UNSIGNED)
BEGIN
  INSERT INTO Maintenance_Reasons (Reason_Name) VALUES (TRIM(p_name));
  SET p_reason_id = LAST_INSERT_ID();
END #$

-- C24) Bakım sebebini pasif / aktif yap (BR-13)
DROP PROCEDURE IF EXISTS sp_set_reason_active #$
CREATE PROCEDURE sp_set_reason_active(
  IN p_reason_id INT UNSIGNED,
  IN p_active    BOOLEAN)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Maintenance_Reasons WHERE Reason_ID = p_reason_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bakım sebebi bulunamadı.';
  END IF;
  UPDATE Maintenance_Reasons SET Is_Active = p_active WHERE Reason_ID = p_reason_id;
END #$

-- C25) Bakım sebebini sil. Hiç kullanılmamış sebep silinir; bir bakım kaydında kullanılmışsa
--      FK (fk_mb_reason, ON DELETE RESTRICT) MySQL Error 1451 verir ve kayıt korunur (BR-13, BR-16).
DROP PROCEDURE IF EXISTS sp_delete_reason #$
CREATE PROCEDURE sp_delete_reason(IN p_reason_id INT UNSIGNED)
BEGIN
  IF NOT EXISTS (SELECT 1 FROM Maintenance_Reasons WHERE Reason_ID = p_reason_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bakım sebebi bulunamadı.';
  END IF;
  DELETE FROM Maintenance_Reasons WHERE Reason_ID = p_reason_id;
END #$

DELIMITER ;

-- =========================================
-- BÖLÜM D: ROLLER VE YETKİLER (GRANT) (BR-14, BR-15, BR-17)
-- İlke (BR-14): hiçbir rol hiçbir tabloya doğrudan yazamaz.
-- Yazma sadece procedure ile; okuma view ile (ve kişisel veri içermeyen
-- Courts / Maintenance_Reasons tabloları için SELECT).
-- Procedure ve view'lar DEFINER (root) yetkisiyle çalıştığı için
-- tabloya yetkisi olmayan kullanıcı da kurallı yoldan işlem yapabilir.
-- Roller ve kullanıcılar veritabanına değil sunucuya aittir; DROP DATABASE
-- onları silmez. Dosya tekrar çalıştırılabilsin diye önce silinip yeniden kurulur.
-- =========================================

-- D1) Roller
DROP ROLE IF EXISTS role_reception, role_accounting, role_manager, role_app;
CREATE ROLE role_reception, role_accounting, role_manager, role_app;

-- D2) Reception: günlük rezervasyonlar, check-in, tesiste rezervasyon ve ödeme,
--     tesiste yeni müşteri kaydı; müşteriyi maskeli görür (BR-07, BR-08, BR-14, BR-17)
--     İptal yetkisi YOK: rezervasyonu sadece sahibi müşteri ya da Manager iptal eder (BR-05).
GRANT EXECUTE ON PROCEDURE setpoint.sp_book_and_pay           TO role_reception;
GRANT EXECUTE ON PROCEDURE setpoint.sp_check_in               TO role_reception;
GRANT EXECUTE ON PROCEDURE setpoint.sp_register_customer      TO role_reception;
GRANT EXECUTE ON PROCEDURE setpoint.sp_find_customer_by_email TO role_reception;
GRANT SELECT ON setpoint.Courts               TO role_reception;
GRANT SELECT ON setpoint.v_court_schedule     TO role_reception;
GRANT SELECT ON setpoint.v_reservation_status TO role_reception;
GRANT SELECT ON setpoint.v_checkin_status     TO role_reception;
GRANT SELECT ON setpoint.v_invoice_totals     TO role_reception;
GRANT SELECT ON setpoint.v_payment_status     TO role_reception;
GRANT SELECT ON setpoint.v_customers_masked   TO role_reception;
GRANT SELECT ON setpoint.v_maintenance_list   TO role_reception;

-- D3) Accounting: faturalar, iade ve finansal raporlar (BR-11, BR-14, BR-19)
GRANT EXECUTE ON PROCEDURE setpoint.sp_refund TO role_accounting;
GRANT SELECT ON setpoint.Courts               TO role_accounting;
GRANT SELECT ON setpoint.v_reservation_status TO role_accounting;
GRANT SELECT ON setpoint.v_pending_refunds    TO role_accounting;
GRANT SELECT ON setpoint.v_payment_status     TO role_accounting;
GRANT SELECT ON setpoint.v_invoice_totals     TO role_accounting;
GRANT SELECT ON setpoint.v_finance_events     TO role_accounting;
GRANT SELECT ON setpoint.v_finance_daily      TO role_accounting;
GRANT SELECT ON setpoint.v_finance_monthly    TO role_accounting;
GRANT SELECT ON setpoint.v_customers_masked   TO role_accounting;

-- D4) Manager: kortlar, fiyatlar, bakımlar, tesis iptalleri, personel, anonimleştirme,
--     bütün raporlar (BR-05, BR-12, BR-13, BR-14, BR-15, BR-17, BR-19)
GRANT EXECUTE ON PROCEDURE setpoint.sp_create_maintenance  TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_archive_maintenance TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_cancel_reservation  TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_anonymize_customer  TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_add_court           TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_update_court        TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_set_court_status    TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_add_staff           TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_update_staff        TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_set_staff_active    TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_add_reason          TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_set_reason_active   TO role_manager;
GRANT EXECUTE ON PROCEDURE setpoint.sp_delete_reason       TO role_manager;
GRANT SELECT ON setpoint.Courts               TO role_manager;
GRANT SELECT ON setpoint.Maintenance_Reasons  TO role_manager;
GRANT SELECT ON setpoint.v_staff_list         TO role_manager;
GRANT SELECT ON setpoint.v_reservation_status TO role_manager;
GRANT SELECT ON setpoint.v_checkin_status     TO role_manager;
GRANT SELECT ON setpoint.v_invoice_totals     TO role_manager;
GRANT SELECT ON setpoint.v_payment_status     TO role_manager;
GRANT SELECT ON setpoint.v_pending_refunds    TO role_manager;
GRANT SELECT ON setpoint.v_customers_masked   TO role_manager;
GRANT SELECT ON setpoint.v_court_schedule     TO role_manager;
GRANT SELECT ON setpoint.v_maintenance_list   TO role_manager;
GRANT SELECT ON setpoint.v_finance_events     TO role_manager;
GRANT SELECT ON setpoint.v_finance_daily      TO role_manager;
GRANT SELECT ON setpoint.v_finance_monthly    TO role_manager;

-- D5) Web uygulaması, müşteri tarafı ve giriş ekranı (BR-04, BR-05, BR-14, BR-15)
--     Boş saatleri ve kortları görür; üye olur, giriş yapar, rezervasyon yapar ve öder,
--     kendi rezervasyonlarını ve faturasını görür, kendi rezervasyonunu iptal eder, profilini düzenler.
GRANT EXECUTE ON PROCEDURE setpoint.sp_book_and_pay           TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_cancel_reservation     TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_register_customer      TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_get_customer_login     TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_get_staff_login        TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_my_reservations        TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_my_invoice             TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_get_customer_profile   TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_update_customer        TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_deactivate_customer    TO role_app;
GRANT EXECUTE ON PROCEDURE setpoint.sp_find_customer_by_email TO role_app;
GRANT SELECT ON setpoint.v_court_schedule TO role_app;
GRANT SELECT ON setpoint.Courts           TO role_app;   -- kort adı ve fiyat listesi (kişisel veri yok)

-- D6) Örnek kullanıcılar (her role bir tane). Şifreler SADECE yerel test içindir.
DROP USER IF EXISTS 'sp_elif'@'localhost', 'sp_zehra'@'localhost',
                    'sp_selin'@'localhost', 'sp_app'@'localhost';
CREATE USER 'sp_elif'@'localhost'  IDENTIFIED BY 'Test.Elif.2026';
CREATE USER 'sp_zehra'@'localhost' IDENTIFIED BY 'Test.Zehra.2026';
CREATE USER 'sp_selin'@'localhost' IDENTIFIED BY 'Test.Selin.2026';
CREATE USER 'sp_app'@'localhost'   IDENTIFIED BY 'Test.App.2026';

GRANT role_reception  TO 'sp_elif'@'localhost';
GRANT role_accounting TO 'sp_zehra'@'localhost';
GRANT role_manager    TO 'sp_selin'@'localhost';
GRANT role_app        TO 'sp_app'@'localhost';

-- Giriş yapınca rol otomatik açık olsun (MySQL 8'de varsayılan olarak kapalı gelir)
SET DEFAULT ROLE role_reception  TO 'sp_elif'@'localhost';
SET DEFAULT ROLE role_accounting TO 'sp_zehra'@'localhost';
SET DEFAULT ROLE role_manager    TO 'sp_selin'@'localhost';
SET DEFAULT ROLE role_app        TO 'sp_app'@'localhost';
