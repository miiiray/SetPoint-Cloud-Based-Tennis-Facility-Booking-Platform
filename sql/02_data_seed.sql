-- =========================================
-- SetPoint - 02_data_seed.sql
-- =========================================
USE setpoint;

-- Personel (2 Manager, 3 Reception, 1 Accounting; 1'i pasif)
INSERT INTO Staff (First_Name, Last_Name, Email, Role, Password_Hash, Is_Active) VALUES
('Selin', 'Aydın',  'selin.aydin@setpoint.com',  'Manager',    REPEAT('x', 60), TRUE),
('Murat', 'Kılıç',  'murat.kilic@setpoint.com',  'Manager',    REPEAT('x', 60), TRUE),
('Elif',  'Şen',    'elif.sen@setpoint.com',     'Reception',  REPEAT('x', 60), TRUE),
('Burak', 'Öz',     'burak.oz@setpoint.com',     'Reception',  REPEAT('x', 60), TRUE),
('Zehra', 'Koç',    'zehra.koc@setpoint.com',    'Accounting', REPEAT('x', 60), TRUE),
('Emre',  'Arslan', 'emre.arslan@setpoint.com',  'Reception',  REPEAT('x', 60), FALSE);

-- Kortlar (1'i kapalı)
INSERT INTO Courts (Court_Name, Price_Per_Person_Hour, Status) VALUES
('Kort 1 - Toprak', 400.00, 'Active'),
('Kort 2 - Sert',   350.00, 'Active'),
('Kort 3 - Kapalı', 450.00, 'Active'),
('Kort 4 - Çim',    300.00, 'Closed');

-- Bakım sebepleri (1'i pasif)
INSERT INTO Maintenance_Reasons (Reason_Name, Is_Active) VALUES
('Zemin bakımı',       TRUE),
('Aydınlatma arızası', TRUE),
('File değişimi',      TRUE),
('Genel temizlik',     TRUE),
('Yağmur hasarı',      FALSE);

-- Müşteriler (15 aktif, 1 pasif, 1 anonimleştirilmiş)
INSERT INTO Customers (First_Name, Last_Name, Email, Phone, Date_of_Birth, Password_Hash, Is_Active, Registered_At) VALUES
('Deniz',  'Kaya',     'deniz.kaya@mail.com',     '+905551110001', '2000-05-10', REPEAT('x', 60), TRUE,  '2026-01-12 10:15:00'),
('Ali',    'Yılmaz',   'ali.yilmaz@mail.com',     '+905551110002', '1998-03-22', REPEAT('x', 60), TRUE,  '2026-01-20 18:40:00'),
('Ece',    'Demir',    'ece.demir@mail.com',      '+905551110003', '2002-11-05', REPEAT('x', 60), TRUE,  '2026-02-03 09:05:00'),
('Can',    'Öztürk',   'can.ozturk@mail.com',     '+905551110004', '1995-07-14', REPEAT('x', 60), TRUE,  '2026-02-17 20:30:00'),
('Zeynep', 'Ak',       'zeynep.ak@mail.com',      '+905551110005', '2004-01-30', REPEAT('x', 60), TRUE,  '2026-03-01 12:00:00'),
('Mert',   'Çelik',    'mert.celik@mail.com',     '+905551110006', '1990-09-09', REPEAT('x', 60), TRUE,  '2026-03-15 15:45:00'),
('Selin',  'Arslan',   'selin.arslan@mail.com',   '+905551110007', '2001-06-18', REPEAT('x', 60), TRUE,  '2026-04-02 11:20:00'),
('Burak',  'Şahin',    'burak.sahin@mail.com',    '+905551110008', '1997-12-01', REPEAT('x', 60), TRUE,  '2026-04-25 19:10:00'),
('Ayşe',   'Koç',      'ayse.koc@mail.com',       '+905551110009', '1999-04-27', REPEAT('x', 60), TRUE,  '2026-05-08 08:55:00'),
('Emir',   'Güneş',    'emir.gunes@mail.com',     '+905551110010', '2010-08-15', REPEAT('x', 60), TRUE,  '2026-06-01 17:30:00'),
('Elif',   'Yıldız',   'elif.yildiz@mail.com',    '+905551110011', '2003-02-11', REPEAT('x', 60), TRUE,  '2026-06-19 13:25:00'),
('Kerem',  'Aydın',    'kerem.aydin@mail.com',    '+905551110012', '1993-10-03', REPEAT('x', 60), TRUE,  '2026-07-07 21:00:00'),
('Naz',    'Polat',    'naz.polat@mail.com',      '+905551110013', '2005-05-23', REPEAT('x', 60), TRUE,  '2026-08-14 10:40:00'),
('Oğuz',   'Kurt',     'oguz.kurt@mail.com',      '+905551110014', '1988-01-19', REPEAT('x', 60), TRUE,  '2026-09-22 16:05:00'),
('Defne',  'Erdem',    'defne.erdem@mail.com',    '+905551110015', '2006-07-07', REPEAT('x', 60), TRUE,  '2026-10-30 09:30:00'),
('Hakan',  'Tekin',    'hakan.tekin@mail.com',    '+905551110016', '1985-11-28', REPEAT('x', 60), FALSE, '2026-02-10 14:00:00'),
('Anonymized', 'Anonymized', 'anon_17@deleted.local', 'ANON17',   '1900-01-01', REPEAT('x', 60), FALSE, '2026-03-05 18:20:00');

-- =========================================
-- Bölüm 3: Rezervasyon, katılımcı, fatura, ödeme, iptal, iade, bakım
-- Bugün: 29 Kasım 2026. Sunum 14 Aralık; gelecek rezervasyonlar 16-20 Aralık.
-- Kort 1'in fiyatı 1 Kasım'da 350 -> 400 TL oldu; eski faturalarda 350 görünür (fiyat dondurma, BR-09).
-- =========================================

-- Rezervasyonlar (ID'ler oluşturulma sırasına göre)
INSERT INTO Reservations (Reservation_ID, Customer_ID, Court_ID, Start_Time, End_Time, Created_At, Checked_In_At, Checked_In_By) VALUES
(1, 1, 1, '2026-09-05 10:00:00', '2026-09-05 12:00:00', '2026-09-01 14:00:00', '2026-09-05 09:55:00', 3),  -- R1: Tamamlandı; 3 kişi
(2, 4, 2, '2026-09-06 18:00:00', '2026-09-06 19:00:00', '2026-09-03 20:10:00', '2026-09-06 17:50:00', 4),  -- R2: Tesiste nakit
(3, 6, 4, '2026-09-12 09:00:00', '2026-09-12 11:00:00', '2026-09-10 09:00:00', '2026-09-12 08:50:00', 6),  -- R3: Şimdi kapalı olan Kort 4; check-in'i o zaman aktif olan Emre yaptı
(4, 17, 3, '2026-09-13 16:00:00', '2026-09-13 18:00:00', '2026-09-11 11:00:00', '2026-09-13 15:58:00', 3),  -- R4: Sonradan anonimleştirilen müşteri; faturası duruyor
(5, 16, 1, '2026-09-20 11:00:00', '2026-09-20 12:00:00', '2026-09-18 12:30:00', '2026-09-20 10:50:00', 4),  -- R5: Sonradan pasif yapılan müşteri
(6, 8, 2, '2026-09-27 19:00:00', '2026-09-27 21:00:00', '2026-09-25 18:00:00', '2026-09-27 18:52:00', 3),  -- R6: Tesiste kart
(7, 5, 1, '2026-10-04 10:00:00', '2026-10-04 11:00:00', '2026-10-01 11:15:00', NULL, NULL),  -- R7: NO_SHOW: gelmedi, iade yok
(8, 2, 3, '2026-10-10 20:00:00', '2026-10-10 22:00:00', '2026-10-07 21:00:00', NULL, NULL),  -- R8: Müşteri iptali, iade yapıldı
(9, 11, 1, '2026-10-11 14:00:00', '2026-10-11 16:00:00', '2026-10-08 16:20:00', '2026-10-11 13:50:00', 4),  -- R9: 3 kişi
(10, 3, 2, '2026-10-18 09:00:00', '2026-10-18 10:00:00', '2026-10-15 10:00:00', '2026-10-18 08:47:00', 4),
(11, 12, 3, '2026-10-24 17:00:00', '2026-10-24 19:00:00', '2026-10-20 19:30:00', '2026-10-24 16:55:00', 3),
(12, 7, 1, '2026-10-25 12:00:00', '2026-10-25 13:00:00', '2026-10-22 08:40:00', NULL, NULL),  -- R12: NO_SHOW
(13, 1, 1, '2026-11-07 10:00:00', '2026-11-07 12:00:00', '2026-11-03 13:00:00', '2026-11-07 09:58:00', 3),  -- R13: 4 kişi; Kort 1'in yeni fiyatı (400)
(14, 9, 2, '2026-11-08 18:00:00', '2026-11-08 19:00:00', '2026-11-05 17:45:00', '2026-11-08 17:59:00', 4),
(15, 13, 3, '2026-11-14 15:00:00', '2026-11-14 17:00:00', '2026-11-10 12:10:00', NULL, NULL),  -- R15: Müşteri iptali, iade yapıldı
(16, 14, 1, '2026-11-21 18:00:00', '2026-11-21 20:00:00', '2026-11-16 20:00:00', '2026-11-21 17:52:00', 3),
(17, 15, 2, '2026-11-22 10:00:00', '2026-11-22 11:00:00', '2026-11-19 22:15:00', '2026-11-22 09:55:00', 4),
(18, 6, 3, '2026-12-17 10:00:00', '2026-12-17 12:00:00', '2026-11-20 09:30:00', NULL, NULL),  -- R18: BAKIM İPTALİ; iade BEKLİYOR
(19, 10, 3, '2026-11-27 19:00:00', '2026-11-27 20:00:00', '2026-11-24 18:30:00', '2026-11-27 18:50:00', 3),  -- R19: 16 yaşındaki Emir
(20, 5, 1, '2026-12-20 09:00:00', '2026-12-20 10:00:00', '2026-11-26 10:30:00', NULL, NULL),  -- R20: Müşteri iptali; iade BEKLİYOR
(21, 1, 1, '2026-12-16 18:00:00', '2026-12-16 20:00:00', '2026-11-26 21:00:00', NULL, NULL),  -- R21: GELECEK
(22, 4, 2, '2026-12-18 10:00:00', '2026-12-18 11:00:00', '2026-11-27 11:00:00', NULL, NULL),  -- R22: GELECEK
(23, 12, 3, '2026-12-19 16:00:00', '2026-12-19 18:00:00', '2026-11-28 14:20:00', NULL, NULL),  -- R23: GELECEK; 3 kişi
(24, 9, 2, '2026-12-20 11:00:00', '2026-12-20 13:00:00', '2026-11-28 19:00:00', NULL, NULL);  -- R24: GELECEK

-- Katılımcılar (rezervasyonu yapan kişi burada değil; en fazla 3)
INSERT INTO Reservation_Participants (Reservation_ID, Customer_ID) VALUES
(1, 2),
(1, 3),
(3, 12),
(6, 9),
(6, 10),
(8, 1),
(9, 13),
(9, 8),
(11, 14),
(13, 2),
(13, 3),
(13, 4),
(15, 5),
(16, 8),
(19, 11),
(21, 2),
(21, 3),
(23, 14),
(23, 7),
(24, 13);

-- Faturalar (numaralar kesilme sırasına göre, boşluksuz)
INSERT INTO Invoices (Invoice_ID, Invoice_Number, Reservation_ID, Issued_At, Price_Per_Person_Hour, Tax_Rate) VALUES
(1, 'INV-000001', 1, '2026-09-01 14:00:00', 350.00, 0.20),
(2, 'INV-000002', 2, '2026-09-03 20:10:00', 350.00, 0.20),
(3, 'INV-000003', 3, '2026-09-10 09:00:00', 300.00, 0.20),
(4, 'INV-000004', 4, '2026-09-11 11:00:00', 450.00, 0.20),
(5, 'INV-000005', 5, '2026-09-18 12:30:00', 350.00, 0.20),
(6, 'INV-000006', 6, '2026-09-25 18:00:00', 350.00, 0.20),
(7, 'INV-000007', 7, '2026-10-01 11:15:00', 350.00, 0.20),
(8, 'INV-000008', 8, '2026-10-07 21:00:00', 450.00, 0.20),
(9, 'INV-000009', 9, '2026-10-08 16:20:00', 350.00, 0.20),
(10, 'INV-000010', 10, '2026-10-15 10:00:00', 350.00, 0.20),
(11, 'INV-000011', 11, '2026-10-20 19:30:00', 450.00, 0.20),
(12, 'INV-000012', 12, '2026-10-22 08:40:00', 350.00, 0.20),
(13, 'INV-000013', 13, '2026-11-03 13:00:00', 400.00, 0.20),
(14, 'INV-000014', 14, '2026-11-05 17:45:00', 350.00, 0.20),
(15, 'INV-000015', 15, '2026-11-10 12:10:00', 450.00, 0.20),
(16, 'INV-000016', 16, '2026-11-16 20:00:00', 400.00, 0.20),
(17, 'INV-000017', 17, '2026-11-19 22:15:00', 350.00, 0.20),
(18, 'INV-000018', 18, '2026-11-20 09:30:00', 450.00, 0.20),
(19, 'INV-000019', 19, '2026-11-24 18:30:00', 450.00, 0.20),
(20, 'INV-000020', 20, '2026-11-26 10:30:00', 400.00, 0.20),
(21, 'INV-000021', 21, '2026-11-26 21:00:00', 400.00, 0.20),
(22, 'INV-000022', 22, '2026-11-27 11:00:00', 350.00, 0.20),
(23, 'INV-000023', 23, '2026-11-28 14:20:00', 450.00, 0.20),
(24, 'INV-000024', 24, '2026-11-28 19:00:00', 350.00, 0.20);

-- Sayaç: son verilen fatura numarası
UPDATE Document_Sequences SET Last_Number = 24 WHERE Seq_Name = 'INVOICE';

-- Ödemeler (her faturanın tam bir ödemesi; online = kart, tesiste = Reception)
INSERT INTO Payments (Payment_ID, Invoice_ID, Payment_Channel, Payment_Method, Paid_At, Received_By) VALUES
(1, 1, 'Online', 'Card', '2026-09-01 14:00:00', NULL),
(2, 2, 'Desk', 'Cash', '2026-09-03 20:10:00', 4),
(3, 3, 'Online', 'Card', '2026-09-10 09:00:00', NULL),
(4, 4, 'Online', 'Card', '2026-09-11 11:00:00', NULL),
(5, 5, 'Online', 'Card', '2026-09-18 12:30:00', NULL),
(6, 6, 'Desk', 'Card', '2026-09-25 18:00:00', 3),
(7, 7, 'Online', 'Card', '2026-10-01 11:15:00', NULL),
(8, 8, 'Online', 'Card', '2026-10-07 21:00:00', NULL),
(9, 9, 'Online', 'Card', '2026-10-08 16:20:00', NULL),
(10, 10, 'Desk', 'Cash', '2026-10-15 10:00:00', 4),
(11, 11, 'Online', 'Card', '2026-10-20 19:30:00', NULL),
(12, 12, 'Online', 'Card', '2026-10-22 08:40:00', NULL),
(13, 13, 'Online', 'Card', '2026-11-03 13:00:00', NULL),
(14, 14, 'Desk', 'Card', '2026-11-05 17:45:00', 4),
(15, 15, 'Online', 'Card', '2026-11-10 12:10:00', NULL),
(16, 16, 'Online', 'Card', '2026-11-16 20:00:00', NULL),
(17, 17, 'Online', 'Card', '2026-11-19 22:15:00', NULL),
(18, 18, 'Online', 'Card', '2026-11-20 09:30:00', NULL),
(19, 19, 'Desk', 'Cash', '2026-11-24 18:30:00', 3),
(20, 20, 'Online', 'Card', '2026-11-26 10:30:00', NULL),
(21, 21, 'Online', 'Card', '2026-11-26 21:00:00', NULL),
(22, 22, 'Desk', 'Card', '2026-11-27 11:00:00', 4),
(23, 23, 'Online', 'Card', '2026-11-28 14:20:00', NULL),
(24, 24, 'Online', 'Card', '2026-11-28 19:00:00', NULL);

-- İptaller (müşteri iptali: personel boş; bakım iptali: Manager)
INSERT INTO Cancellations (Reservation_ID, Cancelled_At, Cancel_Reason, Cancelled_By) VALUES
(8, '2026-10-08 12:00:00', 'Customer Request', NULL),
(15, '2026-11-12 09:00:00', 'Customer Request', NULL),
(18, '2026-11-25 10:00:00', 'Maintenance', 2),
(20, '2026-11-28 15:00:00', 'Customer Request', NULL);

-- İadeler (sadece Accounting: Zehra = 5). İptal edilip iadesi BEKLEYENLER bilerek yok.
INSERT INTO Refunds (Payment_ID, Refunded_At, Refunded_By) VALUES
(8, '2026-10-09 10:00:00', 5),
(15, '2026-11-13 11:30:00', 5);

-- Bakım blokları (1'i arşivlenmiş, 1'i artık pasif olan bir sebeple)
INSERT INTO Maintenance_Blocks (Court_ID, Reason_ID, Start_Time, End_Time, Created_By, Created_At, Archived_By, Archived_At) VALUES
(1, 5, '2026-08-20 08:00:00', '2026-08-20 12:00:00', 1, '2026-08-18 09:00:00', NULL, NULL),  -- Artık pasif olan sebep
(2, 1, '2026-10-05 08:00:00', '2026-10-05 14:00:00', 1, '2026-10-01 09:00:00', NULL, NULL),
(1, 3, '2026-11-20 08:00:00', '2026-11-20 10:00:00', 1, '2026-11-15 10:00:00', 1, '2026-11-15 10:20:00'),  -- Yanlış gün girildi, ARŞİVLENDİ
(1, 3, '2026-11-21 08:00:00', '2026-11-21 10:00:00', 1, '2026-11-15 10:25:00', NULL, NULL),  -- Düzeltilmiş hali
(3, 2, '2026-12-17 08:00:00', '2026-12-17 12:00:00', 2, '2026-11-25 10:05:00', NULL, NULL);  -- Çakışan rezervasyon önce iptal edildi
