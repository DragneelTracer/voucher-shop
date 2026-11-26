# Specyfikacja REST API – VoucherShop

Dokument opisuje **planowane** endpointy backendu. Frontend jest już do nich przygotowany:
wystarczy ustawić `USE_MOCK = false` i `API_BASE_URL` w `js/config.js`.

## Konwencje

- Adres bazowy: `{API_BASE_URL}`, np. `https://api.vouchershop.pl/api/v1`.
- Format danych: JSON (`Content-Type: application/json; charset=utf-8`).
- Kwoty w złotych jako liczby (`150` = 150,00 zł). Daty w ISO 8601 (UTC).
- Uwierzytelnianie: nagłówek `Authorization: Bearer <token>` (JWT) dla endpointów oznaczonych 🔒.
- Endpointy oznaczone 🛡️ wymagają dodatkowo roli `admin` (claim `role` w tokenie, weryfikowany na serwerze).
- Błędy mają jednolitą postać:

```json
{ "message": "Nieprawidłowy e-mail lub hasło.", "code": "INVALID_CREDENTIALS" }
```

| Kod | Znaczenie |
|---|---|
| 200 / 201 | Sukces / utworzono zasób |
| 204 | Sukces bez treści |
| 400 / 422 | Błędne lub niekompletne dane |
| 401 | Brak lub nieważny token |
| 403 | Brak uprawnień (np. endpoint administratora wywołany przez klienta) |
| 404 | Nie znaleziono zasobu |
| 409 | Konflikt (np. e-mail zajęty) |

---

## 1. Vouchery

### `GET /vouchers`
Lista wszystkich aktywnych voucherów z progami cenowymi.
Opcjonalne parametry zapytania: `category`, `minPrice`, `maxPrice`.

**Odpowiedź 200**
```json
[
  {
    "id": "spa",
    "name": "Dzień w SPA",
    "category": "Relaks",
    "description": "Masaż, sauna i chwila wytchnienia w wybranym salonie SPA.",
    "image": "img/spa.jpg",
    "emoji": "💆",
    "gradient": "#ffafbd,#ffc3a0",
    "tiers": [
      { "value": 150, "description": "Masaż relaksacyjny całego ciała (60 min) z aromaterapią." },
      { "value": 250, "description": "Masaż gorącymi kamieniami (90 min) + 2 godziny w strefie saun i jacuzzi." }
    ]
  }
]
```

### `GET /vouchers/:id`
Szczegóły jednego vouchera (struktura jak element listy powyżej).
**404**, gdy voucher nie istnieje.

---

## 2. Uwierzytelnianie

### `POST /auth/register`
**Żądanie**
```json
{ "name": "Anna", "email": "anna@example.com", "password": "haslo1234" }
```
**Odpowiedź 201**
```json
{ "token": "eyJhbGciOiJIUzI1NiIs...", "user": { "id": 12, "name": "Anna", "email": "anna@example.com", "role": "user", "mustChangePassword": false } }
```
Błędy: **422** (walidacja), **409** (e-mail zajęty). Hasło hashowane po stronie serwera (bcrypt / Argon2).

### `POST /auth/login`
**Żądanie**
```json
{ "email": "anna@example.com", "password": "haslo1234" }
```
**Odpowiedź 200** – jak w rejestracji. **401** przy błędnych danych.
Gdy `user.mustChangePassword = true` (hasło zresetowane przez administratora), frontend przekierowuje
na `#/zmiana-hasla`, a serwer może odrzucać inne operacje kodem **403** z `code: "PASSWORD_CHANGE_REQUIRED"`.

### `POST /auth/change-password` 🔒
**Żądanie**
```json
{ "currentPassword": "sAfbuvkN52$3", "newPassword": "NoweHaslo1" }
```
**Odpowiedź 200** – zaktualizowany profil (`mustChangePassword: false`).
Błędy: **422** (złe obecne hasło, nowe = stare, za słabe hasło).

### `POST /auth/logout` 🔒
Unieważnia token. **Odpowiedź 204.**

### `GET /users/me` 🔒
**Odpowiedź 200**
```json
{ "id": 12, "name": "Anna", "email": "anna@example.com", "role": "user", "mustChangePassword": false, "createdAt": "2026-11-04T17:20:00Z" }
```

---

## 3. Koszyk

Koszyk jest przypisany do użytkownika (🔒) lub do sesji gościa (nagłówek `X-Cart-Id`).
W trybie mock przechowywany jest w `localStorage`.

### `GET /cart`
**Odpowiedź 200**
```json
[ { "voucherId": "spa", "value": 400, "qty": 1 } ]
```

### `POST /cart/items`
Dodaje pozycję lub zwiększa ilość, jeśli para (`voucherId`, `value`) już istnieje.
```json
{ "voucherId": "spa", "value": 400, "qty": 2 }
```
**Odpowiedź 200** – aktualna zawartość koszyka.

### `PUT /cart/items/:index`
```json
{ "qty": 3 }
```
`qty < 1` usuwa pozycję. **Odpowiedź 200** – zawartość koszyka.

### `DELETE /cart/items/:index` · `DELETE /cart`
Usuwa pozycję / czyści koszyk. **Odpowiedź 200** – zawartość koszyka (lub `[]`).

---

## 4. Zamówienia

### `POST /orders`
Składa zamówienie. Ceny i suma są **liczone po stronie serwera** na podstawie katalogu.
Dane karty / kod BLIK nie są przesyłane do API – obsługuje je zewnętrzny operator płatności.

**Żądanie**
```json
{
  "customerName": "Anna Nowak",
  "email": "anna@example.com",
  "paymentMethod": "blik",
  "items": [ { "voucherId": "spa", "value": 400, "qty": 1 } ]
}
```
**Odpowiedź 201**
```json
{
  "id": "VS-MH3K2J1A",
  "customerName": "Anna Nowak",
  "email": "anna@example.com",
  "paymentMethod": "blik",
  "status": "paid",
  "items": [
    {
      "voucherId": "spa", "name": "Dzień w SPA", "value": 400, "qty": 1,
      "codes": [ { "code": "VS-AB2C-D3EF", "status": "active", "usedAt": null } ]
    }
  ],
  "total": 400,
  "createdAt": "2026-11-04T17:30:00Z",
  "validUntil": "2027-11-04T17:30:00Z"
}
```
Każda sztuka (`qty`) otrzymuje własny, unikalny kod `VS-XXXX-XXXX` (tabela `voucher_codes`).
Frontend koduje w QR adres `<frontend>/#/weryfikuj/<kod>`.

### `GET /orders` 🔒
Historia zamówień zalogowanego użytkownika (najnowsze pierwsze) – tablica obiektów jak wyżej.

### `GET /orders/:id`
Szczegóły zamówienia. Dostęp: właściciel konta (🔒) lub gość posiadający identyfikator zamówienia.

---

## 5. Kody voucherów (weryfikacja)

### `GET /voucher-codes/:code`
Publiczna weryfikacja kodu (strona otwierana po zeskanowaniu QR). Zwraca tylko dane potrzebne do realizacji;
nazwisko kupującego jest maskowane.

**Odpowiedź 200**
```json
{
  "code": "VS-AB2C-D3EF",
  "voucherId": "spa",
  "voucherName": "Dzień w SPA",
  "value": 400,
  "status": "active",
  "usedAt": null,
  "validUntil": "2027-11-04T17:30:00Z",
  "buyerName": "Anna N."
}
```
`status`: `active` (ważny), `used` (wykorzystany), `expired` (po `validUntil`), `cancelled` (zamówienie anulowane/zwrócone).
**404**, gdy kod nie istnieje. Zalecany limit zapytań (rate limiting), aby utrudnić zgadywanie kodów.

---

## 6. Panel administracyjny 🔒🛡️

Wszystkie endpointy wymagają tokenu użytkownika z rolą `admin`; w przeciwnym razie **403**.

### `GET /admin/users`
Lista użytkowników z liczbą zamówień. Opcjonalnie `?q=` (imię/e-mail), `?page=`, `?limit=`.
```json
[
  { "id": 12, "name": "Anna Nowak", "email": "anna@example.com", "role": "user", "createdAt": "2026-10-12T15:20:00Z",
    "mustChangePassword": false, "orderCount": 2, "totalSpent": 600 }
]
```

### `POST /admin/users/:id/reset-password`
Reset hasła użytkownika. Bez `password` serwer generuje losowe hasło tymczasowe.
Hasło jest zwracane **jednorazowo** (w bazie zapisywany jest tylko skrót). Ustawia `must_change_password = true`
i zapisuje wpis w `admin_audit_log`.
```json
{ "password": "Opcjonalne1" }
```
**Odpowiedź 200**
```json
{ "email": "anna@example.com", "temporaryPassword": "sAfbuvkN52$3", "mustChangePassword": true }
```
Błędy: **404** (brak użytkownika), **422** (za słabe hasło lub próba resetu własnego konta).

### `GET /admin/orders`
Wszystkie zamówienia wszystkich użytkowników (struktura jak w `POST /orders` + `userEmail`).
Parametry (opcjonalne): `status`, `from`, `to` (RRRR-MM-DD), `q` (nr, klient, e-mail, kod),
`sort` (`date` | `total` | `customer` | `id` | `status`), `dir` (`asc` | `desc`), `page`, `limit`.
W trybie mock filtrowanie i sortowanie wykonuje widok.

### `PATCH /admin/orders/:id`
Zmiana statusu zamówienia.
```json
{ "status": "completed" }
```
Dozwolone: `pending`, `paid`, `completed`, `cancelled`, `refunded`. **Odpowiedź 200** – zaktualizowane zamówienie.

### `POST /admin/voucher-codes/:code/redeem`
Oznacza kod jako wykorzystany (realizacja u partnera). Gdy wszystkie kody zamówienia są wykorzystane,
zamówienie otrzymuje status `completed`.
**Odpowiedź 200**
```json
{ "code": "VS-AB2C-D3EF", "status": "used", "usedAt": "2026-11-26T18:12:00Z", "orderId": "VS-MH3K2J1A" }
```
Błędy: **404** (brak kodu), **409** (już wykorzystany), **422** (wygasł / zamówienie anulowane).

---

## Mapowanie na kod frontendu

| Serwis (`js/api/`) | Metoda | Endpoint |
|---|---|---|
| `vouchersService` | `getAll()` | `GET /vouchers` |
| | `getById(id)` | `GET /vouchers/:id` |
| `authService` | `register(data)` | `POST /auth/register` |
| | `login(data)` | `POST /auth/login` |
| | `logout()` | `POST /auth/logout` |
| | `current()` | `GET /users/me` |
| | `changePassword(data)` | `POST /auth/change-password` |
| `cartService` | `get()` / `add()` / `setQty()` / `remove()` / `clear()` | `/cart`, `/cart/items[/:index]` |
| `ordersService` | `create(payload)` | `POST /orders` |
| | `listMine()` | `GET /orders` |
| | `getById(id)` | `GET /orders/:id` |
| | `verifyCode(code)` | `GET /voucher-codes/:code` |
| `adminService` | `listUsers()` | `GET /admin/users` |
| | `resetPassword(id, body)` | `POST /admin/users/:id/reset-password` |
| | `listOrders()` | `GET /admin/orders` |
| | `updateOrderStatus(id, status)` | `PATCH /admin/orders/:id` |
| | `redeemCode(code)` | `POST /admin/voucher-codes/:code/redeem` |
