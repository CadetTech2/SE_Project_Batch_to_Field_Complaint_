# VAN-VGreen — Batch-to-Field Traceability & Complaint Intelligence
**Software Engineering Milestones 01 & 02 | Namal University, Mianwali**

Team: Asim Abid (NUM-BSCS-2023-38), Qazi Muhammad Aoun Farooqi (NUM-BSCS-2024-64), Saad Nawaz (NUM-BSCS-2024-67).

**Fully offline exhibition prototype.** No Firebase, no internet, no backend
server, no IP address, no sign-in card. Everything runs and is stored on the
one phone with fictional dummy data, and saved data persists after closing
and reopening the app. It works in airplane mode.

## Install the APK (for teacher / exhibition checking)

Total 4 steps:

1. Download `VAN-VGreen_Offline_Prototype.apk` from this `Prototype`
   folder in the GitHub repository (or copy it to the phone by USB).
2. Tap the APK file on the Android phone. If Android asks, allow
   "Install unknown apps" for the file manager/browser, then Install.
3. Open **VAN-VGreen**. First launch automatically creates the dummy
   demo data on the phone. No internet, account card or server is needed.
4. Sign in with any demo account below (password `Demo@123`). Allow
   camera permission only for QR scanning; manual batch search works
   without it.

All data is fictional dummy data stored only on that phone, and saved
changes persist after closing and reopening the app.

## Demo logins (password `Demo@123` for all)

| Email | Role |
|---|---|
| admin@vgreen.local | Admin |
| management@vgreen.local | Management |
| production@vgreen.local | Production |
| qc@vgreen.local | QC |
| sales@vgreen.local | Sales / Dispatch |
| distributor@vgreen.local | Distributor |
| subdistributor@vgreen.local | Sub-distributor |
| dealer@vgreen.local | Dealer |
| field@vgreen.local | Field Team |
| farmer@vgreen.local | Farmer / Customer |
| rd@vgreen.local | R&D |

First launch automatically seeds 3 demo products, batches
VG-2026-101…103 with production/QC/inventory/transactions, a dealer, and
4 sample complaints. Example batch: `VG-2026-101`, QR payload
`vg:batch:BAT-001`.

## Reset demo data

Tap **Reset demo data** on the sign-in screen (or Administration page) and
confirm. All saved changes and evidence photos on that phone are deleted
and the fictional seed data is restored — use it before exhibition
rehearsal and before the real presentation.

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk
```

## How it works

- `lib/main.dart` — responsive UI, role-specific screens, forms, QR
  generation/scan, photo picker, analytics, reset confirmation.
- `lib/api.dart` — offline data layer keeping the old `Api.request`
  interface (`/login`, `/snapshot`, `/trace`, `/operation`, `/evidence`,
  `/logout`). Seed data, validation, role checks, stock transactions and
  the complaint/investigation lifecycle are ported from the former Python
  backend (`backend/server.py` in the original Prototype folder).
- Storage: whole workspace state as JSON in the app documents directory
  (`van_vgreen_offline/state.json`), written atomically (temp file +
  rename); evidence photos as files in `van_vgreen_offline/evidence/`
  (max 5 per complaint, 3 MB each, JPEG/PNG/WebP).
- Passwords are stored only as salted PBKDF2-HMAC-SHA256 hashes. Admin can
  create local users and set/reset their passwords in Administration.

## Honest limitations

Data lives **only on that phone** — there is no sync between devices, and
uninstalling the app or clearing its storage deletes saved data. This is an
exhibition prototype with fictional data, not a production system: role
checks run in the app on a single device. Analytics are descriptive and do
not establish defect causation. No ERP, automated crop diagnosis,
compensation or payments are included. Camera QR scanning needs a real
device with camera permission; manual batch search always works.
