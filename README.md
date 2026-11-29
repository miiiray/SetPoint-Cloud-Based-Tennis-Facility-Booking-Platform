# SetPoint – Tennis Court Booking Database

Haliç Üniversitesi · Database Systems I · Lab 3
Ekip: Miray Şahin, Meriç

MySQL 8.4 üzerinde tenis kortu rezervasyon sistemi: rezervasyon, katılımcılar, fatura (boşluksuz numara, fiyat kopyası, KDV), ödeme, iptal, iade, bakım blokları, personel rolleri ve KVKK anonimleştirme.

## Klasörler

| Klasör | İçerik |
|---|---|
| `sql/` | Kurulum dosyaları (sırayla çalıştırılır) |
| `sql/tests/` | Test dosyaları |
| `docs/` | Tasarım kararları, açıklamalı SQL dokümanı, görev listesi, ER diyagramı |

## Kurulum (MySQL Workbench, root bağlantısı)

Her dosyada tümünü seç (Cmd/Ctrl+A) ve Run:

1. `sql/01_schema_ddl.sql` – 12 tablo, PK/FK, CHECK, index. Beklenen: *17 statements executed successfully*. (`setpoint` veritabanını silip yeniden kurar.)
2. `sql/02_data_seed.sql` – test verisi (17 müşteri, 24 rezervasyon, faturalar, ödemeler, iptaller, iadeler, bakımlar).
3. `sql/03_logic.sql` – 9 view, 28 trigger, 7 stored procedure, 4 rol + test kullanıcıları. Beklenen: *131 statements executed successfully*.
4. `sql/04_queries.sql` – 7 rapor sorgusu (çoklu JOIN, GROUP BY/HAVING, RANK, LAG, SUM OVER, CTE). Veri değiştirmez.

Sıra önemlidir: test verisi trigger'lardan önce yüklenir; trigger'lar sadece yeni işlemleri kontrol eder.

## Testler

| Dosya | Ne zaman | Beklenen |
|---|---|---|
| `tests/test_ddl.sql` | Sadece 01'den sonra (boş veritabanı) | Kısıtlar hatalı veriyi reddeder |
| `tests/tutarlilik_kontrol.sql`, `tests/test_views.sql` | 03'ten sonra | Seed verisi tutarlı, view sonuçları doğru |
| `tests/test_triggers.sql` | 03'ten sonra | 69/69 GEÇTİ; ROLLBACK ile kendini temizler |
| `tests/test_procedures.sql` | 03'ten sonra | 28/28 GEÇTİ; veriyi değiştirir → sonra 01 → 02 → 03 |
| `tests/test_br07_br18.sql` | 03'ten sonra | Check-in (SET TIMESTAMP ile) ve saat dilimi/para testleri: 5/5 GEÇTİ; ROLLBACK ile kendini temizler |
| `tests/test_for_update.sql` | 03'ten sonra, iki ayrı bağlantıyla (root + `sp_elif`) adım adım | İkinci işlem bekler, sonra 'kort dolu' (1644); kilit bırakılmazsa 1205 |
| `tests/test_roles.sql` | 1. bölüm root ile, 2. bölüm `sp_elif` bağlantısıyla tek tek | Tabloya yazma Error 1142, yetkisiz procedure Error 1370 |

## Notlar

- Trigger ve procedure'lerde ayraç `DELIMITER #$` kullanıldı. MySQL Workbench 26, `$$` işaretini sunucuya da gönderip Error 1064 veriyor; `#` MySQL'de yorum olduğu için `#$` güvenli. Eski Workbench 8.0'da sorun çıkarsa `03_logic.sql` içinde `#$` → `$$` yapılabilir.
- Test kullanıcılarının şifreleri (`03_logic.sql`, Bölüm D) sadece yerel deneme içindir.
- Teslim ve savunma: 14 Aralık 2026, 09:00.
