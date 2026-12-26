# Architecture & Verification Notes

## System boundary

```
Flutter responsive web / Android
       │ JSON HTTP (local development only)
       ▼
Local API: Authentication → Authorization → Validation → Operation services
       │
       ├── Default: SQLite ACID transaction, persisted workspace + evidence BLOBs
       └── Optional: Firebase Auth emulator + Firestore emulator + Storage emulator
```

The API performs server-side controls; no Flutter widget is trusted as a permission boundary. SQLite writes are transactional. The Firebase emulator adapter is a single-process prototype of the proposed cloud architecture (not a deployed Cloud Functions backend).

## Role permissions used in this implementation

| Role | Product/batch | QC | Distribution / inventory | Complaints | Analytics | Account management |
|---|---|---|---|---|---|---|
| Admin | Read/write | Read/write | All, receipt/dispatch/sale | All + register/investigate | Yes | Yes |
| Management | Read | Read | History | All + investigation | Yes | No |
| Production | Read/write | Read | Factory initial stock, dispatch | Staff records, read | Yes | No |
| QC | Read | Read/write | History | All + investigation | Yes | No |
| Sales / Dispatch | Read | Read | All, receipt/dispatch, dealer master | Staff records, read | Yes | No |
| Distributor / Sub-distributor | Read | Read | Own receipt/dispatch | Own submitted records only | No | No |
| Dealer | Read | Read | Own receipt/dispatch/sale | Own complaints + register | No | No |
| Field Team | Read | Read | History | All + register/investigate | Yes | No |
| Farmer / Customer | Read | Read | No inventory, no other participants' transaction details | Own + register | No | No |
| R&D | Read | Read | History | All + investigation | Yes | No |

These specific role boundaries are implementation assumptions because the SRS describes responsibilities but does not specify every permission in a complete authorization matrix. Confirm them with the requirement provider before real deployment. The local API checks active accounts and current roles for each operation. No delete operation is exposed because the SRS emphasizes preservation of traceability and audit history.

## Entities and reference relationships
- Users: ID, name, unique email, hashed password (local), role, active status, creation/update metadata.
- Products: ID, name, category, description.
- Batches: unique ID and unique batch number, product ID, production date, production details, initial quantity.
- Production/QC: separate record IDs with validated batch reference, chronological date, raw material and test details. Updates preserve audit fields.
- Dealer records: ID, linked participant account, location and contact.
- Inventory: batch ID + location; stock changes occur only through transactions.
- Transactions: unique reference, batch ID, type, source, destination, quantity, date, creator/timestamps. Dispatch reduces sender stock; receipt credits verified receiver and cannot exceed outstanding dispatched quantity; sale decreases dealer stock.
- Customer: name/contact deduplicated when a complaint is submitted.
- Complaint: unique ID, customer, batch and product IDs, field/application information, reported description, status, investigator, findings, corrective action, resolution, evidence and history.
- Evidence: unique ID, image type/name/size/upload time, protected via linked complaint ownership/staff access. SQLite persists BLOBs; Firebase mode stores objects in Storage.

Complaint states: Submitted → Assigned or Under investigation → Under investigation → Resolved → Closed. Resolved or Closed can be reopened with a reason, after which investigation may resume. Every assignment, finding, corrective action, resolution and transition creates history. No automatic cause classification.

## Local API endpoints
| Method | Endpoint | Purpose |
|---|---|---|
| GET | /health | API health |
| POST | /login | Authentication |
| POST | /logout | End session |
| GET | /snapshot | Role-scoped records |
| GET | /trace?key=... | Validate batch number or QR payload |
| GET | /evidence?id=... | Retrieve authorized evidence |
| POST | /operation | Validated operation, unique record ID returned |

Send JSON and an Authorization: Bearer token on protected endpoints. Errors use non-2xx responses, never success flags for failed transactions.

## NFR acceptance plan
| SRS ID | Local implementation / next verification |
|---|---|
| NFR-001 | Role enforcement and current-account authorization implemented; verify every role against RP-approved permission matrix. |
| NFR-002 | Protected evidence, complaint and inventory scoped server-side; run at least 20 unauthorized read/write attempts across roles; production security audit pending. |
| NFR-003 | Duplicate batch/transaction reference checks, matched product/batch, stock validation and atomic SQLite operations; local test covers representative cases. |
| NFR-004 | Test 100 batch searches, 95% within 3 s; not benchmarked. |
| NFR-005 | Test 50 complaint submissions (excluding image upload), 95% within 5 s; not benchmarked. |
| NFR-006 | Local automated restart persistence check passed. |
| NFR-007 | API returns validation/permission errors; client handles timeout and network failure; simulate real network loss and backend outage. |
| NFR-008 | 99% production monthly availability remains a deployment measurement; local single-process server has no availability SLA. |
| NFR-009 | Default loopback HTTP is intentionally development-only; configure HTTPS/TLS and Firebase production services before deployment. |
| NFR-010 | Responsive UI design; run usability test with ten users and validate ≥8 successful completions. |
| NFR-011 | Android and responsive Flutter Web source supplied; verify three Android versions/devices and browsers. |
| NFR-012 | Modular source, tests and trace matrix supplied; initialize Git and publish to the team's actual GitHub repository. |

## Verification status
Executed: backend Python syntax checks and end-to-end local SQLite API test. Pending: Flutter dependency resolution, compilation, widget test, scanner/camera validation, actual emulator test, real-device/usability/load/security acceptance. QR scanning on camera-capable browsers may need HTTPS or localhost plus camera permissions. Cloud Functions, production Firebase credentials, and real ERP integrations are intentionally not deployed.
