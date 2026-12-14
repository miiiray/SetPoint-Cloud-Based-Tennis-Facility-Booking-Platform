# SetPoint – Tennis Court Booking Database

Haliç Üniversitesi · Database Systems I · Lab 3
Ekip: Miray Şahin,Enes Meriç Tükenmez

MySQL 8.4 üzerinde tek bir tenis tesisinin rezervasyon sistemi ve canlı MySQL'e bağlı web uygulaması: rezervasyon ve katılımcılar, fatura (boşluksuz sıralı numara, fiyat kopyası, KDV), ödeme, iptal, iade, bakım blokları, personel rolleri, KVKK maskeleme ve anonimleştirme.

## Klasörler

| Klasör / dosya | İçerik |
|---|---|
| `sql/01_schema_ddl.sql` | 12 tablo, PK/FK (RESTRICT), UNIQUE, CHECK, index, utf8mb4 |
| `sql/02_data_seed.sql` | Test verisi: 32 müşteri, 64 rezervasyon, 69 katılımcı, 64 fatura, 64 ödeme, 9 iptal, 7 iade, 6 bakım (Mart–Aralık 2026) |
| `sql/02b_logic.sql` | 12 view, 27 trigger, 25 stored procedure, 4 rol + test kullanıcıları |
| `sql/03_business_queries.sql` | 7 iş sorgusu: çoklu JOIN, GROUP BY/HAVING, RANK, LAG, SUM OVER + PARTITION BY, CTE |
| `sql/tests/` | Test ve kontrol dosyaları |
| `app/` | Web uygulaması (FastAPI + HTML/CSS), canlı MySQL'e bağlı |
| `scripts/demo_sifreler.py` | Test kullanıcılarına giriş şifresi verir |
| `docs/` | Final ER diyagramı (Crow's Foot) |

## 1. Veritabanı kurulumu (MySQL Workbench, root bağlantısı)

Dosyaları **bu sırayla** açıp her birinde tümünü seç (Cmd/Ctrl+A) ve Run (⚡). Sıra, dosya adlarının alfabetik sırasıdır:

| Sıra | Dosya | Workbench'in altta yazması gereken |
|---|---|---|
| 1 | `sql/01_schema_ddl.sql` | *17 statements executed successfully* (`setpoint` veritabanını silip yeniden kurar) |
| 2 | `sql/02_data_seed.sql` | *13 statements executed successfully* |
| 3 | `sql/02b_logic.sql` | *195 statements executed successfully* |
| 4 | `sql/03_business_queries.sql` | 7 sonuç sekmesi (veri değiştirmez) |

Neden seed (02) trigger'lardan (02b) önce? Trigger'lar sadece yeni işlemleri kontrol eder; geçmiş tarihli test verisi ("geçen ay oynandı") trigger'lar kurulmadan yüklenir. Test verisi yine de bütün kurallara uyar; `tests/tutarlilik_kontrol.sql` bunu kanıtlar.

**Kontrol:** `sql/tests/tutarlilik_kontrol.sql` dosyasını çalıştır. Tek bir tablo çıkar; her satırın `Sonuc` sütunu **GEÇTİ** olmalı.

## 2. Testler

| Dosya | Ne zaman | Beklenen |
|---|---|---|
| `tests/tutarlilik_kontrol.sql` | 02b'den hemen sonra | 32 satırın hepsi GEÇTİ (8 satır sayısı + 24 tutarlılık kontrolü) |
| `tests/test_views.sql` | 02b'den sonra | Yorumlarda yazan değerler (sadece okur) |
| `tests/test_triggers.sql` | 02b'den sonra, tek seferde | 70/70 GEÇTİ; ROLLBACK ile kendini temizler |
| `tests/test_br07_br18.sql` | 02b'den sonra, tek seferde | 5/5 GEÇTİ (check-in SET TIMESTAMP ile, saat dilimi, para); kendini temizler |
| `tests/test_procedures.sql` | 02b'den sonra, tek seferde | 47/47 GEÇTİ (1062, 1451, 1452, 3819 dahil); **veriyi değiştirir** → sonra 01 → 02 → 02b |
| `tests/test_for_update.sql` | İki ayrı bağlantıyla (root + `sp_elif`), adım adım | İkinci işlem bekler, sonra "kort dolu" (1644); kilit bırakılmazsa 1205 |
| `tests/test_roles.sql` | 1. bölüm root ile; 2. ve 3. bölüm `sp_elif` / `sp_selin` bağlantısıyla tek tek | Hiçbir rol tabloya yazamaz (1142); yetkisiz procedure 1370 |
| `tests/test_ddl.sql` | Sadece 01'den sonra (boş veritabanı), tek tek | Kısıtlar hatalı veriyi reddeder (1062, 1451, 1452, 3819, 1265, 1048) |

## 3. Web uygulaması

Python 3.11+ gerekir. Proje klasöründe Terminal (VS Code: Terminal → New Terminal):

```bash
python3 -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
pip install -r requirements.txt
cp .env.example .env               # Windows: copy .env.example .env
python scripts/demo_sifreler.py    # MySQL root şifresini sorar; herkesin şifresi Setpoint.123 olur
uvicorn app.main:app --reload
```

Tarayıcı: http://127.0.0.1:8000

`demo_sifreler.py`, veritabanı her yeniden kurulduğunda (01 → 02 → 02b) tekrar çalıştırılmalıdır. Sonraki açılışlarda sadece `source .venv/bin/activate` ve `uvicorn app.main:app --reload` yeterlidir.

### Demo hesapları (şifre: `Setpoint.123`)

| Giriş sekmesi | E-posta | Açılan ekranlar | MySQL hesabı |
|---|---|---|---|
| Müşteri | `deniz.kaya@mail.com` | Kort ayır (test kartı ile ödeme), Rezervasyonlarım, Fatura, Profil | `sp_app` |
| Personel | `elif.sen@setpoint.com` | Reception: Bugün + check-in, Masada rezervasyon, tesiste yeni üye | `sp_elif` |
| Personel | `zehra.koc@setpoint.com` | Accounting: İadeler ve ödemeler, Faturalar, Finans raporu | `sp_zehra` |
| Personel | `selin.aydin@setpoint.com` | Manager: Panel (Q1–Q7), Rezervasyonlar (tesis iptali), Finans, Kortlar, Bakım, Personel, Müşteriler | `sp_selin` |

Pasif hesap örnekleri: `emre.arslan@setpoint.com` (personel), `hakan.tekin@mail.com` (müşteri) → "Bu hesap pasif durumda."
Online ödeme test kartı: `4242 4242 4242 4242`, ileri bir SKT (örn. `12/28`), herhangi 3 haneli CVV. Kart bilgisi hiçbir yerde saklanmaz (BR-08, BR-17).

### Uygulama veritabanına nasıl bağlanıyor?

- `.env`: bağlantı bilgileri ve her rolün MySQL kullanıcısı (GitHub'a yüklenmez).
- `app/db.py`: MySQL'e bağlanan tek yer. Giriş yapan kişinin rolüne göre o rolün MySQL hesabıyla bağlanır; oturum saat dilimi `+03:00` (BR-18).
- `app/routes/*.py`: her rolün sayfaları. Okumalar view'lardan, bütün yazmalar stored procedure'lerle (`CALL ...`). Hiçbir rol tabloya doğrudan yazamaz (BR-14).
- `app/errors.py`: MySQL hatalarını Türkçe uyarıya çevirir; uygulama çökmez.

## 4. Hocanın kriterleri nerede?

| Kriter | Nerede |
|---|---|
| Canlı MySQL bağlantısı (sahte veri yok) | `app/db.py`; her sayfa view/procedure ile MySQL'den okur |
| CRUD | Create: Üye ol, Kort ayır, Masada rezervasyon, Kort/Personel/Bakım/Sebep ekle · Read: bütün listeler · Update: Profil, Kort fiyatı, Personel rolü, Sebep aktif/pasif · Delete/Archive: Bakım sebebi sil, Bakım arşivle, Rezervasyon iptal, Pasif yap, Anonimleştir |
| 1062 (Unique) uyarısı | Üye ol (aynı e-posta), Profil (aynı telefon), Kortlar (aynı ad), Personel (aynı e-posta), Bakım sebebi (aynı ad) |
| 1451 (FK, silme) uyarısı | Manager → Bakım → kullanılmış bir sebebi (örn. "Yağmur hasarı") **Sil** |
| 1452 (FK, ekleme) uyarısı | Manager → Bakım: iki sekme aç; birinde "Genel temizlik"i sil, diğerinde aynı sebeple bakım oluştur |
| Canlı analitik panel | Manager → Panel (Q1–Q7 + KPI), Finans raporu (günlük / aylık / yıllık) |
| SELECT … FOR UPDATE | `sp_book_and_pay`, `sp_create_maintenance`; `tests/test_for_update.sql` |
| KVKK maskeleme, boşluksuz numara | `v_customers_masked`, `sp_anonymize_customer`; `Document_Sequences` + FOR UPDATE, `tutarlilik_kontrol.sql` K3 |
| M:N ilişkiler | `Reservations` (Customers ↔ Courts), `Reservation_Participants` (Customers ↔ Reservations) |

## Notlar

- Bütün FK'lar `ON DELETE RESTRICT / ON UPDATE RESTRICT`: rezervasyon, fatura, ödeme ve iade kayıtları yasal olarak saklanır, silinmez (BR-16). Gerekçe `01_schema_ddl.sql` başında.
- Trigger ve procedure'lerde ayraç `DELIMITER #$`. MySQL Workbench 26, `$$` işaretini sunucuya da gönderip Error 1064 veriyor; `#` MySQL'de yorum olduğu için `#$` güvenli.
- Test kullanıcılarının MySQL şifreleri (`02b_logic.sql`, Bölüm D) ve demo şifresi sadece yerel deneme içindir.
- Teslim ve savunma: 14 Aralık 2026, 09:00.
