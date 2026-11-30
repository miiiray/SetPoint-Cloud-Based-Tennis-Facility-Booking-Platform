-- =========================================
-- SetPoint - Rol ve yetki testleri (test_roles.sql)
-- BÖLÜM 1: root bağlantısında çalıştırılır (yetkiler doğru verilmiş mi?)
-- BÖLÜM 2: her kullanıcının KENDİ bağlantısında, komut komut çalıştırılır
-- =========================================

-- ---------- BÖLÜM 1 (root) ----------
-- R1: 4 rol ve 4 kullanıcı var mı?
SELECT User, Host, account_locked FROM mysql.user
WHERE User LIKE 'role\_%' OR User LIKE 'sp\_%' ORDER BY User;

-- R2: Hangi kullanıcıya hangi rol verildi?
SELECT FROM_USER AS Rol, TO_USER AS Kullanici FROM mysql.role_edges ORDER BY TO_USER;

-- R3: Rollerin procedure yetkileri
SELECT User AS Rol, Routine_name AS Procedure_Adi, Proc_priv AS Yetki
FROM mysql.procs_priv WHERE User LIKE 'role\_%' ORDER BY User, Routine_name;

-- R4: Rollerin tablo/view yetkileri
SELECT User AS Rol, Table_name AS Tablo_View, Table_priv AS Yetki
FROM mysql.tables_priv WHERE User LIKE 'role\_%' ORDER BY User, Table_name;

-- R5: Hiçbir rolün hiçbir tabloya yazma yetkisi olmamalı (BR-14) -> 0 satır
--     (Manager dahil: kort, personel ve sebep işlemleri de procedure ile yapılır)
SELECT User, Table_name, Table_priv FROM mysql.tables_priv
WHERE User LIKE 'role\_%'
  AND (FIND_IN_SET('Insert', Table_priv) OR FIND_IN_SET('Update', Table_priv) OR FIND_IN_SET('Delete', Table_priv));

-- R5b: Rollerin doğrudan SELECT yetkisi olan TABLOLAR sadece Courts ve Maintenance_Reasons olmalı
--      (kişisel veri yok); diğer her şey view üzerinden
SELECT DISTINCT Table_name FROM mysql.tables_priv
WHERE User LIKE 'role\_%' AND Table_name NOT LIKE 'v\_%';

-- R6: Kullanıcının rolle birlikte gerçek yetkileri
SHOW GRANTS FOR 'sp_elif'@'localhost'  USING role_reception;
SHOW GRANTS FOR 'sp_zehra'@'localhost' USING role_accounting;
SHOW GRANTS FOR 'sp_selin'@'localhost' USING role_manager;
SHOW GRANTS FOR 'sp_app'@'localhost'   USING role_app;

-- ---------- BÖLÜM 2 (sp_elif bağlantısında, tek tek) ----------
-- Bağlantı: kullanıcı sp_elif, şifre Test.Elif.2026, varsayılan şema setpoint
-- SELECT CURRENT_USER(), CURRENT_ROLE();                           -- sp_elif@localhost, role_reception
-- SELECT * FROM setpoint.v_customers_masked;                       -- ÇALIŞIR (maskeli)
-- SELECT * FROM setpoint.Customers;                                 -- Error 1142 (maskesiz veri yok)
-- INSERT INTO setpoint.Invoices (Invoice_Number, Reservation_ID, Price_Per_Person_Hour)
--   VALUES ('INV-999999', 1, 1);                                    -- Error 1142 (doğrudan yazamaz)
-- DELETE FROM setpoint.Reservations WHERE Reservation_ID = 1;       -- Error 1142
-- CALL setpoint.sp_refund(58, 5);                                   -- Error 1370 (Accounting'in işi)
-- CALL setpoint.sp_cancel_reservation(61, 'Customer Request', 1, NULL); -- Error 1370 (iptal: müşteri ya da Manager, BR-05)
-- CALL setpoint.sp_book_and_pay(7, 2, '2026-12-22 10:00:00', 1, '', 'Desk', 'Cash', 3, @r, @i);
--                                                                    -- ÇALIŞIR: tabloya yetkisi yok ama procedure ile ekleyebilir
-- Not: son komut veriyi değiştirir; sonra 01 -> 02 -> 02b ile temizleyin.

-- ---------- BÖLÜM 3 (sp_selin bağlantısında, tek tek) ----------
-- Bağlantı: kullanıcı sp_selin, şifre Test.Selin.2026, varsayılan şema setpoint
-- UPDATE setpoint.Courts SET Price_Per_Person_Hour = 500 WHERE Court_ID = 2;   -- Error 1142 (BR-14: tabloya doğrudan yazamaz)
-- SELECT * FROM setpoint.Staff;                                               -- Error 1142 (şifre hash'leri görünmez)
-- SELECT * FROM setpoint.v_staff_list;                                        -- ÇALIŞIR (hash yok)
-- CALL setpoint.sp_update_court(2, 'Kort 2 - Sert', 360.00);                  -- ÇALIŞIR (procedure ile)
