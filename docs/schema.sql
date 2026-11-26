-- =====================================================================
--  VoucherShop – proponowany schemat relacyjnej bazy danych
--  Dialekt: PostgreSQL 15+ (łatwy do przeniesienia na MySQL/MariaDB)
-- =====================================================================

-- Użytkownicy sklepu. Hasło przechowywane wyłącznie jako skrót (bcrypt/Argon2).
-- role: 'user' (klient) lub 'admin' (dostęp do panelu administracyjnego).
-- must_change_password: TRUE po resecie hasła przez administratora – wymusza zmianę przy logowaniu.
CREATE TABLE users (
    id                   SERIAL       PRIMARY KEY,
    name                 VARCHAR(100) NOT NULL,
    email                VARCHAR(255) NOT NULL UNIQUE,
    password_hash        VARCHAR(255) NOT NULL,
    role                 VARCHAR(10)  NOT NULL DEFAULT 'user' CHECK (role IN ('user','admin')),
    must_change_password BOOLEAN      NOT NULL DEFAULT FALSE,
    password_reset_at    TIMESTAMPTZ,
    created_at           TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Katalog voucherów (oferta).
CREATE TABLE vouchers (
    id          VARCHAR(50)  PRIMARY KEY,            -- slug, np. 'spa'
    name        VARCHAR(150) NOT NULL,
    category    VARCHAR(50)  NOT NULL,
    description TEXT         NOT NULL,
    image_url   VARCHAR(255),
    emoji       VARCHAR(16),
    gradient    VARCHAR(50),                         -- kolory tła zastępczego
    is_active   BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Progi cenowe vouchera (relacja 1:N) wraz z opisem zawartości pakietu.
CREATE TABLE voucher_tiers (
    id          SERIAL        PRIMARY KEY,
    voucher_id  VARCHAR(50)   NOT NULL REFERENCES vouchers(id) ON DELETE CASCADE,
    value       NUMERIC(10,2) NOT NULL CHECK (value > 0),
    description TEXT          NOT NULL,
    UNIQUE (voucher_id, value)
);

-- Zamówienia. user_id może być NULL – zakup jako gość.
CREATE TABLE orders (
    id             VARCHAR(20)   PRIMARY KEY,        -- np. 'VS-MH3K2J1A'
    user_id        INTEGER       REFERENCES users(id) ON DELETE SET NULL,
    customer_name  VARCHAR(150)  NOT NULL,
    email          VARCHAR(255)  NOT NULL,
    payment_method VARCHAR(10)   NOT NULL CHECK (payment_method IN ('card','blik')),
    status         VARCHAR(20)   NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending','paid','completed','cancelled','refunded')),
    total          NUMERIC(10,2) NOT NULL CHECK (total >= 0),
    valid_until    TIMESTAMPTZ   NOT NULL,           -- data ważności voucherów (zakup + 12 mies.)
    created_at     TIMESTAMPTZ   NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ                       -- ostatnia zmiana statusu (panel admina)
);

-- Pozycje zamówienia (relacja N:M między orders a voucher_tiers).
-- Cena i nazwa są kopiowane w chwili zakupu, aby zmiany katalogu nie zmieniały historii.
CREATE TABLE order_items (
    id           SERIAL        PRIMARY KEY,
    order_id     VARCHAR(20)   NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    voucher_id   VARCHAR(50)   NOT NULL REFERENCES vouchers(id),
    voucher_name VARCHAR(150)  NOT NULL,
    unit_value   NUMERIC(10,2) NOT NULL CHECK (unit_value > 0),
    qty          INTEGER       NOT NULL CHECK (qty BETWEEN 1 AND 20)
);

-- Kody voucherów (bilety z QR): jeden wiersz na każdą kupioną sztukę (order_items.qty).
-- Kod w formacie 'VS-XXXX-XXXX' jest losowany kryptograficznie i unikalny w całej bazie.
CREATE TABLE voucher_codes (
    id            SERIAL       PRIMARY KEY,
    order_item_id INTEGER      NOT NULL REFERENCES order_items(id) ON DELETE CASCADE,
    code          VARCHAR(16)  NOT NULL UNIQUE,
    status        VARCHAR(10)  NOT NULL DEFAULT 'active' CHECK (status IN ('active','used')),
    used_at       TIMESTAMPTZ,
    redeemed_by   INTEGER      REFERENCES users(id) ON DELETE SET NULL,  -- admin/partner realizujący
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CHECK ((status = 'used') = (used_at IS NOT NULL))
);
-- Status „wygasł” / „unieważniony” wyliczany jest w zapytaniu na podstawie
-- orders.valid_until oraz orders.status – nie jest przechowywany (brak redundancji).

-- Dziennik działań administratora (np. reset hasła, zmiana statusu, realizacja kodu).
CREATE TABLE admin_audit_log (
    id          SERIAL       PRIMARY KEY,
    admin_id    INTEGER      NOT NULL REFERENCES users(id),
    action      VARCHAR(40)  NOT NULL,     -- 'password_reset' | 'order_status' | 'code_redeem'
    target_type VARCHAR(20)  NOT NULL,     -- 'user' | 'order' | 'voucher_code'
    target_id   VARCHAR(40)  NOT NULL,
    details     JSONB,                     -- np. {"from":"paid","to":"completed"}; NIGDY hasło
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Indeksy pod najczęstsze zapytania.
CREATE INDEX idx_vouchers_category ON vouchers(category);
CREATE INDEX idx_orders_user       ON orders(user_id, created_at DESC);
CREATE INDEX idx_order_items_order ON order_items(order_id);
CREATE INDEX idx_orders_status     ON orders(status, created_at DESC);   -- filtr w panelu admina
CREATE INDEX idx_codes_item        ON voucher_codes(order_item_id);
CREATE INDEX idx_audit_created     ON admin_audit_log(created_at DESC);

-- Widok pomocniczy: kody z wyliczonym statusem (używany przez GET /voucher-codes/:code).
CREATE VIEW voucher_codes_status AS
SELECT c.code, oi.voucher_name, oi.unit_value, o.customer_name, o.valid_until, c.used_at,
       CASE WHEN o.status IN ('cancelled','refunded') THEN 'cancelled'
            WHEN c.status = 'used'                    THEN 'used'
            WHEN o.valid_until < now()                THEN 'expired'
            ELSE 'active' END AS status
FROM voucher_codes c
JOIN order_items oi ON oi.id = c.order_item_id
JOIN orders o       ON o.id  = oi.order_id;

-- Przykładowe dane
-- Konto administratora (hasło ustawiane przy wdrożeniu; poniżej tylko przykładowy skrót bcrypt).
INSERT INTO users (name, email, password_hash, role) VALUES
 ('Administrator', 'admin@voucher.pl', '$2b$12$zmien.ten.skrot.przy.wdrozeniu....................', 'admin');
INSERT INTO vouchers (id, name, category, description, image_url, emoji, gradient) VALUES
 ('spa', 'Dzień w SPA', 'Relaks', 'Masaż, sauna i chwila wytchnienia w wybranym salonie SPA.', 'img/spa.jpg', '💆', '#ffafbd,#ffc3a0');
INSERT INTO voucher_tiers (voucher_id, value, description) VALUES
 ('spa', 150, 'Masaż relaksacyjny całego ciała (60 min) z aromaterapią.'),
 ('spa', 250, 'Masaż gorącymi kamieniami (90 min) + 2 godziny w strefie saun i jacuzzi.'),
 ('spa', 400, 'Całodniowy pakiet: masaż (90 min), zabieg na twarz, strefa saun i basen, lunch i herbata ziołowa.');
