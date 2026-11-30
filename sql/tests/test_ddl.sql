-- =========================================
-- SetPoint - DDL testleri (test_ddl.sql)
-- Önce 01_schema_ddl.sql'i baştan çalıştırın (boş veritabanı).
-- Her testi TEK TEK seçip Run'a basın.
-- =========================================
USE setpoint;

-- ---------- HAZIRLIK (hepsi BAŞARILI olmalı) ----------
INSERT INTO Customers (First_Name, Last_Name, Email, Phone, Date_of_Birth, Password_Hash)
VALUES ('Deniz', 'Kaya', 'deniz@mail.com', '+905551112233', '2000-05-10', REPEAT('x', 60));

INSERT INTO Staff (First_Name, Last_Name, Email, Role, Password_Hash)
VALUES ('Selin', 'Aydın', 'selin@setpoint.com', 'Manager', REPEAT('x', 60));

INSERT INTO Courts (Court_Name, Price_Per_Person_Hour) VALUES ('Kort 1', 400.00);

INSERT INTO Maintenance_Reasons (Reason_Name) VALUES ('Zemin bakımı');

-- ---------- CUSTOMERS ----------
-- T1 -> 1062 (aynı e-posta, büyük harfle)
INSERT INTO Customers (First_Name, Last_Name, Email, Phone, Date_of_Birth, Password_Hash)
VALUES ('Ali', 'Can', 'DENIZ@mail.com', '+905559998877', '1999-01-01', REPEAT('x', 60));

-- T2 -> 3819 (e-posta biçimi yanlış)
INSERT INTO Customers (First_Name, Last_Name, Email, Phone, Date_of_Birth, Password_Hash)
VALUES ('Ali', 'Can', 'ali.mail.com', '+905559998877', '1999-01-01', REPEAT('x', 60));

-- T3 -> 3819 (telefon + ile başlamıyor)
INSERT INTO Customers (First_Name, Last_Name, Email, Phone, Date_of_Birth, Password_Hash)
VALUES ('Ali', 'Can', 'ali@mail.com', '05559998877', '1999-01-01', REPEAT('x', 60));

-- ---------- STAFF / COURTS ----------
-- T4 -> 1265 (ENUM dışı rol)
INSERT INTO Staff (First_Name, Last_Name, Email, Role, Password_Hash)
VALUES ('Ayşe', 'Yıldız', 'ayse@setpoint.com', 'Admin', REPEAT('x', 60));

-- T5 -> 3819 (fiyat 0)
INSERT INTO Courts (Court_Name, Price_Per_Person_Hour) VALUES ('Kort 2', 0);

-- ---------- RESERVATIONS ----------
-- T6 -> 3819 (4 saat: ck_res_duration)
INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
VALUES (1, 1, '2026-12-20 10:00:00', '2026-12-20 14:00:00');

-- T7 -> 3819 (10:30, tam saat değil: ck_res_full_hour)
INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
VALUES (1, 1, '2026-12-20 10:30:00', '2026-12-20 11:30:00');

-- T8 -> 3819 (07:00, çalışma saati dışında: ck_res_hours)
INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
VALUES (1, 1, '2026-12-20 07:00:00', '2026-12-20 08:00:00');

-- T9 -> 1452 (999 numaralı müşteri yok: FK)
INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
VALUES (999, 1, '2026-12-20 10:00:00', '2026-12-20 11:00:00');

-- T10 -> BAŞARILI (geçerli rezervasyon, ID = 1)
INSERT INTO Reservations (Customer_ID, Court_ID, Start_Time, End_Time)
VALUES (1, 1, '2026-12-20 10:00:00', '2026-12-20 11:00:00');

-- T11 -> 3819 (check-in zamanı var, yapan personel yok: ck_res_checkin_pair)
UPDATE Reservations SET Checked_In_At = '2026-12-20 09:50:00' WHERE Reservation_ID = 1;

-- T12 -> 1451 (rezervasyonu olan müşteri silinemez: ON DELETE RESTRICT)
DELETE FROM Customers WHERE Customer_ID = 1;

-- ---------- RESERVATION_PARTICIPANTS ----------
-- T13a -> BAŞARILI
INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (1, 1);
-- T13b -> 1062 (aynı kişi aynı rezervasyona ikinci kez: birleşik PK)
INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES (1, 1);

-- ---------- CANCELLATIONS ----------
-- T14 -> 3819 (müşteri iptalinde personel dolu olamaz: ck_cancel_staff)
INSERT INTO Cancellations (Reservation_ID, Cancel_Reason, Cancelled_By)
VALUES (1, 'Customer Request', 1);

-- ---------- INVOICES ----------
-- T15 -> 3819 (numara biçimi yanlış: ck_inv_number)
INSERT INTO Invoices (Invoice_Number, Reservation_ID, Price_Per_Person_Hour)
VALUES ('INV-1', 1, 400.00);

-- T16a -> BAŞARILI
INSERT INTO Invoices (Invoice_Number, Reservation_ID, Price_Per_Person_Hour)
VALUES ('INV-000001', 1, 400.00);
-- T16b -> 1062 (aynı rezervasyona ikinci fatura: 1:1)
INSERT INTO Invoices (Invoice_Number, Reservation_ID, Price_Per_Person_Hour)
VALUES ('INV-000002', 1, 400.00);

-- ---------- PAYMENTS ----------
-- T17 -> 3819 (online ödeme nakit olamaz: ck_pay_online_card)
INSERT INTO Payments (Invoice_ID, Payment_Channel, Payment_Method)
VALUES (1, 'Online', 'Cash');

-- T18 -> 3819 (tesiste ödemede alan personel zorunlu: ck_pay_receiver)
INSERT INTO Payments (Invoice_ID, Payment_Channel, Payment_Method, Received_By)
VALUES (1, 'Desk', 'Cash', NULL);

-- T19a -> BAŞARILI (online kart ödemesi)
INSERT INTO Payments (Invoice_ID, Payment_Channel, Payment_Method)
VALUES (1, 'Online', 'Card');

-- ---------- REFUNDS ----------
-- T19b -> 1048 (iadeyi onaylayan personel boş olamaz: NOT NULL)
INSERT INTO Refunds (Payment_ID, Refunded_By) VALUES (1, NULL);

-- ---------- MAINTENANCE_BLOCKS ----------
-- T20 -> 3819 (arşivleyen var, arşiv zamanı yok: ck_mb_archive)
INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By, Archived_By)
VALUES (1, 1, '2026-12-21 08:00:00', '2026-12-21 12:00:00', 1, 1);

-- =========================================
-- Testler bitti. Veritabanını temizlemek için
-- 01_schema_ddl.sql'i baştan çalıştırın, sonra 02_data_seed.sql ve 02b_logic.sql.
-- =========================================
