# VAN-VGreen — Batch-to-Field Traceability & Complaint Intelligence
**Software Engineering Milestones 01 & 02 | Namal University, Mianwali**

Team: Asim Abid (NUM-BSCS-2023-38), Qazi Muhammad Aoun Farooqi (NUM-BSCS-2024-64), Saad Nawaz (NUM-BSCS-2024-67).

A responsive Flutter/Dart application and a locally hosted API. The demo uses fictional products, accounts, stock and complaints. It supports real CRUD workflows, QR generation/scan, inventory transactions, photo evidence, complaint investigation, and complaint analytics. The interface adapts to Android phones and desktop/mobile browsers.

## 1. Run locally on Windows (recommended)
Prerequisites: Flutter stable SDK with Dart 3.5+, Chrome, Python 3.10+; Android Studio/SDK only if building Android. Run `flutter doctor` first. Initial Flutter dependency downloads require Internet.

1. Extract this ZIP. Open the `van_vgreen` folder in VS Code. **Quick start:** after installing Flutter/Python, double-click `run-local.bat` (or run `bash run-local.sh` on macOS/Linux with Chrome). This performs initial setup and starts both the backend and Flutter web. Alternatively use the manual steps below.
2. Open a terminal in that folder:
   ```powershell
   python setup_flutter.py
   ```
   This creates standard Flutter Android/Web runner files without replacing `lib/`, then runs `flutter pub get`. Alternatively double-click `setup_flutter.bat`.
3. Terminal 1 — persistent local API:
   ```powershell
   python backend/server.py
   ```
   Keep it running. API health: http://127.0.0.1:8088/health.
4. Terminal 2 — Flutter web:
   ```powershell
   flutter run -d chrome --web-port 8090 --dart-define=API_URL=http://127.0.0.1:8088
   ```
   Chrome opens automatically. You can also use `run_backend.bat` and `run_web.bat` after the setup script. Use the browser's mobile device emulation to inspect the compact layout. Camera permission is needed for live QR scans; manual batch search also works.
5. Sign in using `admin@vgreen.local` / `Demo@123`. Role chips on the login screen populate demo account credentials.

## 2. Android emulator or physical Android phone
After setup, run `flutter devices`, then start your Android emulator and run:
```powershell
flutter run -d <device-id> --dart-define=API_URL=http://10.0.2.2:8088
```
For a USB-connected Android device, use `adb reverse tcp:8088 tcp:8088`, then:
```powershell
flutter run -d <device-id> --dart-define=API_URL=http://127.0.0.1:8088
```
Grant camera permission. The Android debug runner permits HTTP for this loopback development API. Do not expose the demo API on a public network. For a mobile browser on the same machine, just run the web version. A real phone's browser requires a secure HTTPS origin for camera access and an API address reachable from that phone.

## 3. Demo logins
All accounts use **Demo@123** (fictional test credentials only).
| Email | Role |
|---|---|
| admin@vgreen.local | Administrator |
| management@vgreen.local | Management |
| production@vgreen.local | Production |
| qc@vgreen.local | Quality control |
| sales@vgreen.local | Sales / Dispatch |
| distributor@vgreen.local | Distributor |
| subdistributor@vgreen.local | Sub-distributor |
| dealer@vgreen.local | Dealer |
| field@vgreen.local | Field Team |
| farmer@vgreen.local | Farmer / Customer |
| rd@vgreen.local | Research & Development |

Example batch number: `VG-2026-101`. QR payload: `vg:batch:BAT-001`. The QR dialog generates a real QR code for a registered batch. Scan using another screen or print the code.

## 4. Try a complete operational scenario
1. Sign in as production: register a product, create a unique batch, record production and raw-material source, set initial stock (e.g. 100 units).
2. Sign in as QC: open that batch, record the test, measurements/date and Pass/Fail/Pending result.
3. Search the batch number or scan its QR. Review production, QC, distribution, dealer information and audit details.
4. Sign in as production or sales: dispatch 40 units from factory to the demo dealer. Use a unique dispatch reference. The source decreases by 40; goods remain in transit until receipt.
5. Sign in as dealer: Receive 40 against that dispatch reference, using a different unique receipt reference. Sell 10 units using an independent sale reference. The dealer has 30 units remaining. Excess, duplicate or unmatched transactions are rejected.
6. Sign in as a field officer or farmer: submit the matched product and batch, customer, crop, location, source, dose & unit, application date/method, season, complaint description, and up to five JPEG/PNG/WebP images (3 MB each).
7. Sign in as QC/management: locate the complaint, assign an investigator, record findings and corrective action, resolve, close or reopen with reason. Review linked batch records and investigation timeline.
8. Sign in as management: explore analytics by product, batch, location, crop, dealer, season, status, and application method. Filter submission dates, inspect recurring combinations, and view or copy a CSV summary.
9. Sign in as admin: create, modify, deactivate or reactivate accounts. Account role and record permissions are enforced on the server.

## 5. Backend choices
### Default: fully local SQLite
No cloud project, Firebase credentials or Python dependencies are required. `backend/data/vgreen.sqlite3` stores the demo records and evidence. SQLite uses an immediate transaction for every operation; invalid operations roll back. Passwords use salted PBKDF2; session tokens are server-side, expire after 12 hours, and are invalidated on logout or API restart. Keep the database file to retain data. To reset the demo, stop the API, make a backup, and remove the local DB file.

### Optional: Firebase Local Emulator Suite (SRS architecture prototype)
The included emulator driver uses Firebase Authentication for sign-in/account provisioning, Cloud Firestore for workspace data, and Cloud Storage for evidence. The local Python API performs controlled backend processing instead of deployed Cloud Functions. This adapter is **provided but not executed in this environment**. The default tested configuration is SQLite.

Install Node.js, Java (for Firestore emulator), Firebase CLI (`npm install -g firebase-tools`) and Python Firebase Admin SDK (`python -m pip install -r backend/requirements-firebase.txt`).

In terminal 1 (from project root):
```
firebase emulators:start --project demo-vgreen --only auth,firestore,storage --import=./firebase-data --export-on-exit=./firebase-data
```
For first startup, if the import folder does not exist, omit `--import=./firebase-data`. Emulator UI is at http://localhost:4000. In Windows PowerShell terminal 2:
```powershell
$env:VG_FIREBASE="1"
$env:FIRESTORE_EMULATOR_HOST="127.0.0.1:8080"
$env:FIREBASE_AUTH_EMULATOR_HOST="127.0.0.1:9099"
$env:STORAGE_EMULATOR_HOST="http://127.0.0.1:9199"
python backend/server.py
```
Then run Flutter as above. The SQLite and Firebase emulator stores are independent. To keep demo data between emulator restarts, export/import the emulator data. Do not use a production project ID. Firestore and Storage client rules deny direct access; requests go through the authorized API. The emulator driver uses one small workspace JSON document and separate evidence objects, and is intended for a single local API process. Before production migrate to per-record Firestore collections, proper Firestore transactions and Cloud Functions, cloud-grade auth/session management, HTTPS/TLS, backups, monitoring, security testing and Firebase Storage rules. Auth provisioning and Firestore writes are not an atomic cross-service transaction in this prototype.

## 6. Code structure
- `lib/main.dart`: responsive UI, role-specific screens, forms, QR, photo picker, reports.
- `lib/api.dart`: HTTP API client with timeout/errors.
- `backend/server.py`: role enforcement, account authentication, stock transaction service, complaint lifecycle, evidence and persistence.
- `backend/firebase_store.py`: optional local Firebase emulator adapter.
- `backend/test_api.py`: reproducible API workflow/integrity test.
- `docs/requirements_traceability.csv`: all 85 SRS requirement IDs and implementation notes (not a formal acceptance certificate).
- `docs/architecture.md`: role model, data model, limitations and verification checklist.

## 7. Verification and scope
Run:
```
python backend/test_api.py
flutter analyze
flutter test
flutter build web
```
The end-to-end Python API smoke test exercises the default local backend. Flutter SDK, mobile camera and Firebase emulators were not available in the creation environment, so Flutter compilation/device testing and emulator verification must be done on your machine. Run `dart format lib test` if you want standard formatting. No claim is made that all performance, security, compatibility or availability targets have been independently verified. This is a working-source local-development implementation, not a production deployment; no ERP, automated crop diagnosis, compensation or payments are included. Analytics are descriptive and do not automatically establish defect causation.
