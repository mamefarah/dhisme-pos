# Release candidate 1.2.0-rc.1 (build 4): operator guide

Branch `claude/design-batch-2` (PR #52). App ID `com.dukaandhisme.dhisme_pos`.
Android versionName `1.2.0-rc.1`, versionCode `4`, targetSdk 36.

---

## 1. Release signing key: keep the existing one

An upload/release keystore already exists and is the app's signing identity. **Do not create a new one.**
Phones that install an APK signed with this key will accept updates only when they are signed with the same key.

| Item | Value |
|---|---|
| File | `D:\AI-DEVELOPMENT\dhisme-pos\android\upload-keystore.jks` (gitignored, never committed) |
| Passwords / alias | `D:\AI-DEVELOPMENT\dhisme-pos\android\key.properties` (gitignored, never committed) |
| Alias | `upload` |
| Certificate | CN=Muhammed Farah, OU=S-Tech, O=S-Tech, L=Jigjiga, ST=Somali Region, C=ET |
| Key | RSA 2048, SHA384withRSA, created 2026-12-19, valid until 2054-05-06 |
| SHA-256 fingerprint (public) | `28:BA:2C:36:A3:37:78:D6:28:8F:6A:8B:5D:49:DA:06:FA:74:EB:79:EE:59:22:FD:2B:AF:B8:85:48:C2:70:09` |

`production-release.yml` now **fails** unless both the APK and the AAB carry exactly this fingerprint.

### Back up the key now (do this before anything else)
At the moment the keystore exists in only one folder on one computer. If that disk fails, no future update can be installed over the pilot copies.
1. Copy `upload-keystore.jks` **and** `key.properties` to two separate offline places, for example an encrypted USB drive and a password-manager file attachment.
2. Keep the passwords in a password manager, separate from the USB copy.
3. Never email the files, put them in chat, or commit them.

---

## 2. Add the four GitHub signing secrets (no values are printed)

Run these in **Git Bash** from `D:\AI-DEVELOPMENT\dhisme-pos\android`. In Claude Code you can type them with a leading `!`.
Each command pipes the value straight into `gh secret set` from the file, so nothing appears on screen or in shell history.

```bash
cd /d/AI-DEVELOPMENT/dhisme-pos/android
base64 -w0 upload-keystore.jks | gh secret set ANDROID_KEYSTORE_BASE64 --repo mamefarah/dhisme-pos
grep '^storePassword=' key.properties | cut -d= -f2- | tr -d '\r\n' | gh secret set ANDROID_STORE_PASSWORD --repo mamefarah/dhisme-pos
grep '^keyAlias='      key.properties | cut -d= -f2- | tr -d '\r\n' | gh secret set ANDROID_KEY_ALIAS      --repo mamefarah/dhisme-pos
grep '^keyPassword='   key.properties | cut -d= -f2- | tr -d '\r\n' | gh secret set ANDROID_KEY_PASSWORD   --repo mamefarah/dhisme-pos
gh secret list --repo mamefarah/dhisme-pos
```
The final command should list six names: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `ANDROID_STORE_PASSWORD`, `SUPABASE_ANON_KEY`, `SUPABASE_URL`. GitHub never shows the values.

Alternative (web): GitHub → repo → **Settings → Secrets and variables → Actions → New repository secret**. Paste each value. For the keystore, paste the output of `base64 -w0 upload-keystore.jks` (copy it to the clipboard with `| clip` and don't display it).

`SUPABASE_ANON_KEY` must stay a **publishable** (`sb_publishable_…`) or legacy **anon** key. The workflow refuses `sb_secret_…` and service-role keys.

---

## 3. Produce the signed RC (after section 2)

```bash
gh workflow run production-release.yml --repo mamefarah/dhisme-pos --ref claude/design-batch-2
gh run watch --repo mamefarah/dhisme-pos $(gh run list --repo mamefarah/dhisme-pos --workflow production-release.yml --limit 1 --json databaseId -q '.[0].databaseId') --exit-status
gh run download --repo mamefarah/dhisme-pos -n dukaan-dhisme-pos-signed-production-release -D D:/AI-DEVELOPMENT/releases/1.2.0-rc.1
```
The artifact is kept for **1 day**, so download it straight away. It contains `dukaan-dhisme-pos.aab`, `dukaan-dhisme-pos.apk`, `RELEASE_METADATA.txt`, and `SHA256SUMS`.
Check it: `cd D:/AI-DEVELOPMENT/releases/1.2.0-rc.1 && sha256sum -c SHA256SUMS`.

---

## 4. Supabase dashboard settings (hosted project)

Open https://supabase.com/dashboard → select the Dukaan Dhisme project.

**4.1 Password rules (must match the app: 12+ characters, upper, lower, digit, symbol)**
1. Left menu **Authentication** → **Sign In / Providers** → open **Email**.
2. **Minimum password length**: `12`.
3. **Password requirements**: choose **Lowercase, uppercase letters, digits and symbols**.
4. **Prevent use of leaked passwords**: available only on the Pro plan or above. On Free this stays off (accepted pilot limitation, see the release checklist).
5. Click **Save**.
6. Check: in the app, try to register with `DhismePilot2026` (no symbol). The phone should refuse it before sending. The server enforces the same rule for any other client.

**4.2 Email confirmation and redirect URL**
The app handles both choices: with confirmation on, it shows "Check Your Email" after sign-up.
1. **Authentication** → **Sign In / Providers** → **Email** → **Confirm email**:
   - **On** (recommended if owners use real inboxes). They must tap the email link before signing in.
   - **Off** only if pilot accounts use addresses nobody can open.
2. **Authentication** → **URL Configuration** → **Site URL**: the app has no web page or deep link, so the confirmation link lands on this address after confirming. Set it to a page you control (for example the store's website), not `http://localhost:3000`.
   Leave **Redirect URLs** empty; the app doesn't use them.
3. **Authentication** → **Emails** (templates): optionally edit the "Confirm signup" text to say "After confirming, return to the Dukaan Dhisme app and sign in."

**4.3 Confirm the hosted database has the migrations this RC needs (read-only)**
1. **SQL Editor** → New query → paste and **Run**. This only reads; it changes nothing:
   ```sql
   select version, name from supabase_migrations.schema_migrations order by version desc limit 6;
   ```
2. Expected: rows named `041_owner_reports_and_workflows`, `040_transaction_correctness`, `039_super_admin_and_usernames`. The RC depends on 039–041.
3. `042_bind_operation_requests` is **optional** for this RC. It keeps the same function signatures and adds the
   "retry with a changed cart/split is refused" guard. It is not on `main` yet; deploy it only with explicit approval
   (`supabase db push`, or paste the file into SQL Editor) after taking a backup.
4. If 041 or earlier is missing, stop and do not distribute the RC. Report what the query returned.

**4.4 Do not change**
- Do not enable other providers (Google, magic link, phone). The app supports email + password only.
- Do not rotate the anon/publishable key without updating the `SUPABASE_ANON_KEY` GitHub secret and rebuilding.
- Do not run any SQL from this guide against production. No migration is part of this RC.

---

## 5. Real-device acceptance checklist

Use the signed APK from section 3 on the actual pilot phones. Record phone model, Android version, and pass/fail for each line.

**Install and start**
- [ ] Remove any older debug-signed validation build first (a different key means Android will refuse to update over it).
- [ ] Install `dukaan-dhisme-pos.apk` (allow "Install unknown apps" for the file manager or browser used).
- [ ] App icon and name look right. The splash shows the logo with no jump into the first screen.
- [ ] Android Settings → Apps → Dukaan Dhisme → App details shows version 1.2.0-rc.1 (the app itself has no About screen).
- [ ] Close the app fully, then open it: the sign-in screen (or dashboard, if signed in) appears within about 3 seconds. Note the phone model if it is slower.
- [ ] With Wi-Fi/data off, the app opens and shows a friendly "no connection" message, not a crash.

**Accounts and roles**
- [ ] Owner registers a new store and lands on the Owner Dashboard.
- [ ] A weak password (`DhismePilot2026`) is refused with a plain message.
- [ ] Owner creates a manager invite and a seller invite. Each person joins on their own phone and lands on the correct home screen.
- [ ] Manager and seller do not see Store Settings, Approvals decisions, or Employees/Invites.
- [ ] Seller cannot open Sales Reports.
- [ ] Sign out and sign back in. Close the app fully and reopen; the user is still signed in.

**Selling and money (write expected totals on paper, compare)**
- [ ] Add products with buying price, selling price, and minimum stock. Receive stock.
- [ ] Cash sale: stock goes down once. Receipt total is correct.
- [ ] Mixed payment (cash + bank + mobile): the keyboard Next key walks the three fields; "Splits match the total" is visible above Complete; the sale saves once.
- [ ] Double-tap Complete quickly: only **one** sale appears in Sales History.
- [ ] Turn off data at the moment of pressing Complete, turn it on, retry: still only one sale.
- [ ] Seller discount above 2% is refused; manager above 5% is refused.
- [ ] Credit request: it appears as Draft in Sales History, is **not** counted in the history total or the dashboard Today Sales, and the owner sees it under Approvals. After approval, customer debt rises by the sale amount.
- [ ] Record a customer payment; debt goes down by exactly that amount.
- [ ] Full and partial return: stock comes back and the refund equals the returned lines.
- [ ] Expense recorded, then visible in reports.
- [ ] Dashboard Today Sales equals the Sales History "Today" total (both exclude drafts).

**End of day**
- [ ] Seller submits cash closing. The live difference shown while counting matches expected minus counted.
- [ ] After submitting, a new sale by that seller is blocked with a clear message.
- [ ] Owner reviews the closing. The submit time shows in local phone time.

**Two stores (isolation)**
- [ ] Register a second owner/store on another phone. Neither store sees the other's products, customers, sales, or employees.

**Screens and layout (360dp phones)**
- [ ] Pull-to-refresh on: customer statement, employees, expenses, notifications, categories, suppliers, supplier detail. No error, no blank screen.
- [ ] Somali and English: long product and customer names wrap or ellipsize; no text is cut off on buttons.
- [ ] All buttons are easy to tap with a thumb.

**Upgrade path**
- [ ] Keep the RC installed, then later install the next signed build over it: data and sign-in survive. (This only works with the same key; see section 1.)
