-- =========================================
-- SetPoint - 01_schema_ddl.sql
-- 12 tablo: PK, FK, UNIQUE, CHECK, index. utf8mb4 (Türkçe karakterler), InnoDB (transaction, FK, kilit).
-- Çalıştırma sırası: 01 -> 02 -> 02b -> 03
--
-- Referans kuralları (cascade rules): bütün FK'larda ON DELETE RESTRICT / ON UPDATE RESTRICT.
-- Bilinçli tercih: CASCADE kullanılsaydı bir müşteri ya da kort silinince ona bağlı rezervasyon,
-- fatura ve ödeme kayıtları da silinirdi; bu yasal kayıtların kaybı demektir (BR-16: rezervasyon,
-- fatura, ödeme, iade ve bakım kayıtları hiçbir zaman silinmez). RESTRICT, bağlı kaydı olan satırın
-- silinmesini MySQL Error 1451 ile reddeder; ana kayıtlar silinmez, pasif yapılır / kapatılır.
-- =========================================
DROP DATABASE IF EXISTS setpoint;
CREATE DATABASE setpoint
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;
USE setpoint;
SET time_zone = '+03:00';

-- 1) Customers
CREATE TABLE Customers (
  Customer_ID    INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  First_Name     VARCHAR(50)  NOT NULL,
  Last_Name      VARCHAR(50)  NOT NULL,
  Email          VARCHAR(254) NOT NULL,
  Phone          VARCHAR(16)  NOT NULL,
  Date_of_Birth  DATE         NOT NULL,
  Password_Hash  CHAR(60)     NOT NULL,
  Is_Active      BOOLEAN      NOT NULL DEFAULT TRUE,
  Registered_At  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT uq_customers_email UNIQUE (Email),
  CONSTRAINT uq_customers_phone UNIQUE (Phone),
  CONSTRAINT ck_customers_email CHECK (Email LIKE '%_@_%._%'),
  CONSTRAINT ck_customers_phone CHECK (
        Phone REGEXP '^\\+[1-9][0-9]{7,14}$'
     OR Phone REGEXP '^ANON[0-9]+$')
) ENGINE = InnoDB;

-- 2) Staff
CREATE TABLE Staff (
  Staff_ID       INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  First_Name     VARCHAR(50)  NOT NULL,
  Last_Name      VARCHAR(50)  NOT NULL,
  Email          VARCHAR(254) NOT NULL,
  Role           ENUM('Reception','Accounting','Manager') NOT NULL,
  Password_Hash  CHAR(60)     NOT NULL,
  Is_Active      BOOLEAN      NOT NULL DEFAULT TRUE,

  CONSTRAINT uq_staff_email UNIQUE (Email),
  CONSTRAINT ck_staff_email CHECK (Email LIKE '%_@_%._%')
) ENGINE = InnoDB;

-- 3) Courts
CREATE TABLE Courts (
  Court_ID               INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Court_Name             VARCHAR(40)  NOT NULL,
  Price_Per_Person_Hour  DECIMAL(8,2) NOT NULL,
  Status                 ENUM('Active','Closed') NOT NULL DEFAULT 'Active',

  CONSTRAINT uq_courts_name  UNIQUE (Court_Name),
  CONSTRAINT ck_courts_price CHECK (Price_Per_Person_Hour > 0)
) ENGINE = InnoDB;

-- 4) Maintenance_Reasons
CREATE TABLE Maintenance_Reasons (
  Reason_ID    INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Reason_Name  VARCHAR(50) NOT NULL,
  Is_Active    BOOLEAN     NOT NULL DEFAULT TRUE,

  CONSTRAINT uq_reasons_name UNIQUE (Reason_Name)
) ENGINE = InnoDB;

-- 5) Document_Sequences
CREATE TABLE Document_Sequences (
  Seq_Name     VARCHAR(30)  PRIMARY KEY,
  Last_Number  INT UNSIGNED NOT NULL DEFAULT 0
) ENGINE = InnoDB;

INSERT INTO Document_Sequences (Seq_Name, Last_Number) VALUES ('INVOICE', 0);

-- 6) Reservations
CREATE TABLE Reservations (
  Reservation_ID  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Customer_ID     INT UNSIGNED NOT NULL,
  Court_ID        INT UNSIGNED NOT NULL,
  Start_Time      DATETIME     NOT NULL,
  End_Time        DATETIME     NOT NULL,
  Created_At      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Checked_In_At   DATETIME     NULL,
  Checked_In_By   INT UNSIGNED NULL,

  CONSTRAINT fk_res_customer FOREIGN KEY (Customer_ID)
    REFERENCES Customers (Customer_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_res_court FOREIGN KEY (Court_ID)
    REFERENCES Courts (Court_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_res_checkin_staff FOREIGN KEY (Checked_In_By)
    REFERENCES Staff (Staff_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,

  CONSTRAINT ck_res_order    CHECK (End_Time > Start_Time),
  CONSTRAINT ck_res_full_hour CHECK (
        MINUTE(Start_Time) = 0 AND SECOND(Start_Time) = 0
    AND MINUTE(End_Time)   = 0 AND SECOND(End_Time)   = 0),
  CONSTRAINT ck_res_duration CHECK (TIMESTAMPDIFF(HOUR, Start_Time, End_Time) BETWEEN 1 AND 3),
  CONSTRAINT ck_res_same_day CHECK (DATE(Start_Time) = DATE(End_Time)),
  CONSTRAINT ck_res_hours    CHECK (HOUR(Start_Time) >= 8 AND HOUR(End_Time) <= 23),
  CONSTRAINT ck_res_checkin_pair CHECK ((Checked_In_At IS NULL) = (Checked_In_By IS NULL)),

  INDEX idx_res_court_time    (Court_ID, Start_Time, End_Time),
  INDEX idx_res_customer_time (Customer_ID, Start_Time)
) ENGINE = InnoDB;

-- 7) Reservation_Participants
CREATE TABLE Reservation_Participants (
  Reservation_ID  INT UNSIGNED NOT NULL,
  Customer_ID     INT UNSIGNED NOT NULL,

  PRIMARY KEY (Reservation_ID, Customer_ID),
  CONSTRAINT fk_part_reservation FOREIGN KEY (Reservation_ID)
    REFERENCES Reservations (Reservation_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_part_customer FOREIGN KEY (Customer_ID)
    REFERENCES Customers (Customer_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,

  INDEX idx_part_customer (Customer_ID)
) ENGINE = InnoDB;

-- 8) Cancellations
CREATE TABLE Cancellations (
  Cancellation_ID  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Reservation_ID   INT UNSIGNED NOT NULL,
  Cancelled_At     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Cancel_Reason    ENUM('Customer Request','Maintenance','Facility Decision') NOT NULL,
  Cancelled_By     INT UNSIGNED NULL,

  CONSTRAINT uq_cancel_reservation UNIQUE (Reservation_ID),
  CONSTRAINT fk_cancel_reservation FOREIGN KEY (Reservation_ID)
    REFERENCES Reservations (Reservation_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_cancel_staff FOREIGN KEY (Cancelled_By)
    REFERENCES Staff (Staff_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_cancel_staff CHECK ((Cancel_Reason = 'Customer Request') = (Cancelled_By IS NULL))
) ENGINE = InnoDB;

-- 9) Invoices
CREATE TABLE Invoices (
  Invoice_ID             INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Invoice_Number         CHAR(10)     NOT NULL,
  Reservation_ID         INT UNSIGNED NOT NULL,
  Issued_At              DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Price_Per_Person_Hour  DECIMAL(8,2) NOT NULL,
  Tax_Rate               DECIMAL(4,2) NOT NULL DEFAULT 0.20,

  CONSTRAINT uq_inv_number      UNIQUE (Invoice_Number),
  CONSTRAINT uq_inv_reservation UNIQUE (Reservation_ID),
  CONSTRAINT fk_inv_reservation FOREIGN KEY (Reservation_ID)
    REFERENCES Reservations (Reservation_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_inv_number CHECK (Invoice_Number REGEXP '^INV-[0-9]{6}$'),
  CONSTRAINT ck_inv_price  CHECK (Price_Per_Person_Hour > 0),
  CONSTRAINT ck_inv_tax    CHECK (Tax_Rate >= 0 AND Tax_Rate < 1)
) ENGINE = InnoDB;

-- 10) Payments
CREATE TABLE Payments (
  Payment_ID       INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Invoice_ID       INT UNSIGNED NOT NULL,
  Payment_Channel  ENUM('Online','Desk') NOT NULL,
  Payment_Method   ENUM('Card','Cash')   NOT NULL,
  Paid_At          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Received_By      INT UNSIGNED NULL,

  CONSTRAINT uq_pay_invoice UNIQUE (Invoice_ID),
  CONSTRAINT fk_pay_invoice FOREIGN KEY (Invoice_ID)
    REFERENCES Invoices (Invoice_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_pay_staff FOREIGN KEY (Received_By)
    REFERENCES Staff (Staff_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_pay_online_card CHECK (Payment_Channel = 'Desk' OR Payment_Method = 'Card'),
  CONSTRAINT ck_pay_receiver    CHECK ((Payment_Channel = 'Online') = (Received_By IS NULL))
) ENGINE = InnoDB;

-- 11) Refunds
CREATE TABLE Refunds (
  Refund_ID    INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Payment_ID   INT UNSIGNED NOT NULL,
  Refunded_At  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Refunded_By  INT UNSIGNED NOT NULL,

  CONSTRAINT uq_ref_payment UNIQUE (Payment_ID),
  CONSTRAINT fk_ref_payment FOREIGN KEY (Payment_ID)
    REFERENCES Payments (Payment_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_ref_staff FOREIGN KEY (Refunded_By)
    REFERENCES Staff (Staff_ID) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE = InnoDB;

-- 12) Maintenance_Blocks
CREATE TABLE Maintenance_Blocks (
  Block_ID     INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  Court_ID     INT UNSIGNED NOT NULL,
  Reason_ID    INT UNSIGNED NOT NULL,
  Start_Time   DATETIME     NOT NULL,
  End_Time     DATETIME     NOT NULL,
  Created_By   INT UNSIGNED NOT NULL,
  Created_At   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  Archived_By  INT UNSIGNED NULL,
  Archived_At  DATETIME     NULL,

  CONSTRAINT fk_mb_court FOREIGN KEY (Court_ID)
    REFERENCES Courts (Court_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_mb_reason FOREIGN KEY (Reason_ID)
    REFERENCES Maintenance_Reasons (Reason_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_mb_created_by FOREIGN KEY (Created_By)
    REFERENCES Staff (Staff_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_mb_archived_by FOREIGN KEY (Archived_By)
    REFERENCES Staff (Staff_ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_mb_order   CHECK (End_Time > Start_Time),
  CONSTRAINT ck_mb_archive CHECK ((Archived_By IS NULL) = (Archived_At IS NULL)),

  INDEX idx_mb_court_time (Court_ID, Start_Time, End_Time)
) ENGINE = InnoDB;
