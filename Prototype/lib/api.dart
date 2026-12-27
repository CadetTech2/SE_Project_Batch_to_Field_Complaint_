import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// Fully offline data layer for VAN-VGreen (exhibition prototype).
///
/// No Firebase, no internet, no backend server and no IP address. Everything
/// runs and is stored on the phone itself:
///
/// * The whole workspace state (users, products, batches, production, qc,
///   dealers, inventory, transactions, complaints, customers) is one JSON
///   document saved atomically (temp file + rename) in the app documents
///   directory, so saved data survives closing and reopening the app.
/// * Complaint evidence photos are files in an `evidence/` folder beside
///   the state file (max 5 per complaint, 3 MB each).
/// * First launch seeds the fictional demo data automatically.
/// * Login is local against the seeded/admin-created users. Passwords are
///   stored only as salted PBKDF2-HMAC-SHA256 hashes, never plaintext.
/// * [Api.resetDemoData] wipes state + evidence back to the seed for
///   exhibition rehearsal.
///
/// The public [Api.request] interface matches the old HTTP backend
/// (`/login`, `/snapshot`, `/trace`, `/operation`, `/evidence`, `/logout`),
/// so the UI in main.dart barely changed. Seed data, validation, role
/// checks, stock rules and the complaint lifecycle are ported faithfully
/// from backend/server.py. Data lives only on this phone: uninstalling the
/// app or clearing its storage deletes saved data.
typedef Json = Map<String, dynamic>;

const int maxEvidenceBytes = 3 * 1024 * 1024; // 3 MB per photo, local storage.
const int maxEvidenceFiles = 5;

const List<String> _roles = [
  'Admin',
  'Management',
  'Production',
  'QC',
  'Sales / Dispatch',
  'Distributor',
  'Sub-distributor',
  'Dealer',
  'Field Team',
  'Farmer / Customer',
  'R&D',
];
const Set<String> _staff = {
  'Admin',
  'Management',
  'Production',
  'QC',
  'Sales / Dispatch',
  'Field Team',
  'R&D',
};
const Set<String> _inv = {
  'Admin',
  'Production',
  'Sales / Dispatch',
  'Distributor',
  'Sub-distributor',
  'Dealer',
};
const Set<String> _register = {
  'Admin',
  'Field Team',
  'Dealer',
  'Farmer / Customer',
};
const Set<String> _investigate = {
  'Admin',
  'Management',
  'QC',
  'Field Team',
  'R&D',
};
const List<String> _tables = [
  'users',
  'products',
  'batches',
  'production',
  'qc',
  'dealers',
  'inventory',
  'transactions',
  'complaints',
  'customers',
];

class ApiException implements Exception {
  final String message;
  final int status;
  ApiException(this.message, this.status);
  @override
  String toString() => message;
}

void _require(bool condition, String message, [int status = 400]) {
  if (!condition) throw ApiException(message, status);
}

String _now() {
  final t = DateTime.now().toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}T'
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}+00:00';
}

final Random _random = Random.secure();
String _ident(String prefix) {
  final hex = List.generate(
    5,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join().toUpperCase();
  return '$prefix-$hex';
}

Json _deepCopy(Json value) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);

List<Json> _rows(Json state, String table) => (state[table] as List)
    .map((x) => Map<String, dynamic>.from(x as Map))
    .toList();

/// Returns the live (mutable) list for [table] inside [state], normalising
/// entries to `Map<String, dynamic>` so mutations stick.
List<dynamic> _liveRows(Json state, String table) {
  final raw = state[table];
  if (raw is! List) {
    state[table] = <dynamic>[];
    return state[table] as List<dynamic>;
  }
  for (var i = 0; i < raw.length; i++) {
    if (raw[i] is Map && raw[i] is! Map<String, dynamic>) {
      raw[i] = Map<String, dynamic>.from(raw[i] as Map);
    }
  }
  return raw;
}

String _txt(Json d, String key, [int maxLen = 500, bool required = true]) {
  final v = d[key];
  if (v == null && !required) return '';
  _require(v is String, '$key must be text.');
  final text = (v as String).trim();
  _require(
    (text.isNotEmpty || !required) && text.length <= maxLen,
    'Enter a valid $key (max $maxLen characters).',
  );
  return text;
}

num _positive(Json d, String key) {
  final v = d[key];
  _require(v is! bool, '$key must be a positive number.');
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  _require(
    n != null &&
        n.isFinite &&
        n > 0 &&
        n <= 1e9 &&
        (n * 1000).roundToDouble() == n * 1000,
    '$key must be positive, with at most 3 decimal places.',
  );
  final value = n!;
  return value == value.roundToDouble() ? value.toInt() : value;
}

String _date(Json d, String key, {bool notFuture = true}) {
  final v = _txt(d, key, 10);
  final parsed = DateTime.tryParse(v);
  _require(
    parsed != null &&
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v) &&
        parsed.toIso8601String().substring(0, 10) == v,
    '$key must be YYYY-MM-DD.',
  );
  if (notFuture) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    _require(v.compareTo(today) <= 0, '$key cannot be in the future.');
  }
  return v;
}

Json _audit(Json u, [Json? old]) => {
  'createdBy': old?['createdBy'] ?? u['id'],
  'createdAt': old?['createdAt'] ?? _now(),
  'updatedBy': u['id'],
  'updatedAt': _now(),
};

Json _find(Json state, String table, dynamic id) {
  for (final row in _liveRows(state, table)) {
    final map = row as Json;
    if (map['id'] == id) return map;
  }
  final label = table.endsWith('s')
      ? table.substring(0, table.length - 1)
      : table;
  throw ApiException(
    '${label[0].toUpperCase()}${label.substring(1)} not found.',
    404,
  );
}

void _can(Json u, Set<String> roles) =>
    _require(roles.contains(u['role']), 'Access denied for this role.', 403);

Json _publicUser(Json u) => {
  for (final e in u.entries)
    if (e.key != 'password') e.key: e.value,
};

bool _isStaff(Json u) => _staff.contains(u['role']);
bool _visibleComplaint(Json u, Json c) =>
    _isStaff(u) || c['createdBy'] == u['id'];

String _scope(Json u) {
  if (u['role'] == 'Admin' || u['role'] == 'Sales / Dispatch') return '*';
  if (u['role'] == 'Production') return 'factory';
  return '${u['id']}';
}

bool _allowedLocation(Json u, String loc) =>
    _scope(u) == '*' || _scope(u) == loc;

Json _batchLookup(Json state, String key) {
  var k = key.trim();
  if (k.toLowerCase().startsWith('vg:batch:')) k = k.substring(9);
  for (final row in _liveRows(state, 'batches')) {
    final b = row as Json;
    if (k.toLowerCase() == '${b['number']}'.toLowerCase() ||
        k.toLowerCase() == '${b['id']}'.toLowerCase()) {
      return b;
    }
  }
  throw ApiException('Batch not found or invalid QR code.', 404);
}

Json? _stock(Json state, String batch, String loc) {
  for (final row in _liveRows(state, 'inventory')) {
    final x = row as Json;
    if (x['batchId'] == batch && x['location'] == loc) return x;
  }
  return null;
}

num _balance(Json state, String batch, String loc) =>
    (_stock(state, batch, loc)?['quantity'] as num?) ?? 0;

void _adjust(Json state, String batch, String loc, num delta, Json u) {
  final rounded = ((_balance(state, batch, loc) + delta) * 1000).round() / 1000;
  _require(rounded >= 0, 'Insufficient available stock.', 409);
  final num q = rounded == rounded.roundToDouble() ? rounded.toInt() : rounded;
  final row = _stock(state, batch, loc);
  if (row != null) {
    row['quantity'] = q;
    row.addAll(_audit(u, row));
  } else {
    _liveRows(state, 'inventory').add({
      'id': _ident('INV'),
      'batchId': batch,
      'location': loc,
      'quantity': q,
      ..._audit(u),
    });
  }
}

void _history(Json c, Json u, String action, [Json extra = const {}]) {
  final history = (c['history'] as List?) ?? <dynamic>[];
  c['history'] = history;
  history.add({
    'id': _ident('HST'),
    'by': u['name'],
    'userId': u['id'],
    'at': _now(),
    'action': action,
    ...extra,
  });
  c.addAll(_audit(u, c));
}

const int _pbkdf2Iterations = 100000;

/// Salted PBKDF2-HMAC-SHA256, stored as `saltHex$iterations$hashHex`.
/// Demo-grade local credential storage; never store plaintext passwords.
String _hashPassword(String password, [String? saltHex]) {
  final salt = saltHex != null
      ? _hexDecode(saltHex)
      : List<int>.generate(16, (_) => _random.nextInt(256));
  final derived = _pbkdf2(password, salt, _pbkdf2Iterations);
  return '${_hexEncode(salt)}\$$_pbkdf2Iterations\$${_hexEncode(derived)}';
}

bool _verifyPassword(String password, String stored) {
  final parts = stored.split('\$');
  if (parts.length != 3) return false;
  final iterations = int.tryParse(parts[1]);
  if (iterations == null || iterations <= 0) return false;
  final derived = _pbkdf2(password, _hexDecode(parts[0]), iterations);
  final expected = _hexDecode(parts[2]);
  if (derived.length != expected.length) return false;
  var diff = 0;
  for (var i = 0; i < derived.length; i++) {
    diff |= derived[i] ^ expected[i];
  }
  return diff == 0;
}

List<int> _pbkdf2(String password, List<int> salt, int iterations) {
  final hmac = Hmac(sha256, utf8.encode(password));
  // Single 32-byte block is enough for a SHA-256 sized derived key.
  var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final result = List<int>.from(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= u[j];
    }
  }
  return result;
}

String _hexEncode(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> _hexDecode(String hex) => [
  for (var i = 0; i + 1 < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];

/// Demo seed, ported exactly from backend/server.py `seed()`.
/// All people, products, batches and complaints are fictional demo data.
/// Every demo account uses password Demo@123, stored only as a salted
/// PBKDF2 hash (computed once and shared by the seed users).
Json _seed() {
  final s = <String, dynamic>{for (final t in _tables) t: <dynamic>[]};
  const demoUsers = [
    ('Admin', 'admin', 'System Administrator'),
    ('Management', 'management', 'Management'),
    ('Production', 'production', 'Production Officer'),
    ('QC', 'qc', 'Quality Officer'),
    ('Sales / Dispatch', 'sales', 'Dispatch Officer'),
    ('Distributor', 'distributor', 'Regional Distributor'),
    ('Sub-distributor', 'subdistributor', 'Local Distributor'),
    ('Dealer', 'dealer', 'Green Fields Dealer'),
    ('Field Team', 'field', 'Field Officer'),
    ('Farmer / Customer', 'farmer', 'Sample Farmer'),
    ('R&D', 'rd', 'Research Officer'),
  ];
  final demoPasswordHash = _hashPassword('Demo@123');
  for (var i = 0; i < demoUsers.length; i++) {
    final (role, email, name) = demoUsers[i];
    _liveRows(s, 'users').add({
      'id': 'USR-${(i + 1).toString().padLeft(3, '0')}',
      'name': name,
      'email': '$email@vgreen.local',
      'password': demoPasswordHash,
      'role': role,
      'active': true,
      'createdAt': _now(),
      'createdBy': 'seed',
      'updatedAt': _now(),
      'updatedBy': 'seed',
    });
  }
  final u = _rows(s, 'users').first;
  const products = [
    (
      'PRD-001',
      'VGreen Growth Plus',
      'Fertilizer',
      'Demo crop nutrition product.',
    ),
    (
      'PRD-002',
      'VGreen Soil Care',
      'Soil conditioner',
      'Demo soil-support product.',
    ),
    (
      'PRD-003',
      'VGreen Micro Mix',
      'Micronutrient',
      'Demo micronutrient product.',
    ),
  ];
  for (final (id, name, category, description) in products) {
    _liveRows(s, 'products').add({
      'id': id,
      'name': name,
      'category': category,
      'description': description,
      ..._audit(u),
    });
  }
  for (var i = 0; i < 3; i++) {
    final b = <String, dynamic>{
      'id': 'BAT-${(i + 1).toString().padLeft(3, '0')}',
      'number': 'VG-2026-${101 + i}',
      'productId': 'PRD-${(i + 1).toString().padLeft(3, '0')}',
      'productionDate': '2026-10-01',
      'details': 'Demonstration production lot',
      'initialStock': 600,
      ..._audit(u),
    };
    _liveRows(s, 'batches').add(b);
    _liveRows(s, 'production').add({
      'id': _ident('PRO'),
      'batchId': b['id'],
      'date': '2026-10-01',
      'details': 'Blended and packed; demonstration data.',
      'rawMaterial': 'Sample supplier A',
      ..._audit(u),
    });
    _liveRows(s, 'qc').add({
      'id': _ident('QC'),
      'batchId': b['id'],
      'test': 'Moisture',
      'measurement': '2.1%',
      'date': '2026-10-02',
      'status': 'Pass',
      'remarks': 'Sample result',
      ..._audit(u),
    });
    _adjust(s, b['id'] as String, 'factory', 500, u);
    _adjust(s, b['id'] as String, 'USR-008', 100, u);
    _liveRows(s, 'transactions').addAll([
      {
        'id': _ident('TX'),
        'reference': 'INIT-${i + 1}',
        'kind': 'Initial stock',
        'batchId': b['id'],
        'quantity': 600,
        'source': '',
        'destination': 'factory',
        'date': '2026-10-01',
        'notes': 'Demo',
        ..._audit(u),
      },
      {
        'id': _ident('TX'),
        'reference': 'DSP-${i + 1}',
        'kind': 'Dispatch',
        'batchId': b['id'],
        'quantity': 100,
        'source': 'factory',
        'destination': 'USR-008',
        'date': '2026-10-03',
        'notes': 'Demo',
        ..._audit(u),
      },
      {
        'id': _ident('TX'),
        'reference': 'REC-${i + 1}',
        'kind': 'Receipt',
        'batchId': b['id'],
        'quantity': 100,
        'source': 'factory',
        'destination': 'USR-008',
        'dispatchReference': 'DSP-${i + 1}',
        'date': '2026-10-04',
        'notes': 'Demo',
        ..._audit(u),
      },
    ]);
  }
  _liveRows(s, 'dealers').add({
    'id': 'DLR-001',
    'name': 'Green Fields Dealer',
    'location': 'Mianwali',
    'phone': 'Demo contact',
    'userId': 'USR-008',
    ..._audit(u),
  });
  const complaints = [
    ('Wheat', 'Mianwali', 'Submitted', 'Rabi'),
    ('Wheat', 'Mianwali', 'Under investigation', 'Rabi'),
    ('Cotton', 'Karak', 'Resolved', 'Kharif'),
    ('Wheat', 'Bhakkar', 'Assigned', 'Rabi'),
  ];
  final fieldOfficer = _rows(s, 'users')[8];
  for (var i = 0; i < complaints.length; i++) {
    final (crop, loc, status, season) = complaints[i];
    final c = <String, dynamic>{
      'id': 'CMP-${(i + 1).toString().padLeft(3, '0')}',
      'customerId': 'CUS-${(i + 1).toString().padLeft(3, '0')}',
      'farmer': 'Sample grower ${i + 1}',
      'contact': 'Demo contact',
      'productId': i < 3 ? 'PRD-001' : 'PRD-002',
      'batchId': i < 3 ? 'BAT-001' : 'BAT-002',
      'crop': crop,
      'location': loc,
      'dealerId': 'DLR-001',
      'source': 'Green Fields Dealer',
      'dose': 2.5,
      'unit': 'kg/acre',
      'applicationDate': '2026-10-15',
      'method': 'Broadcast',
      'season': season,
      'description': 'Reported uneven crop response (fictional sample).',
      'status': status,
      'assignee': '',
      'findings': '',
      'correctiveAction': '',
      'resolution': status == 'Resolved' ? 'Sample resolved.' : '',
      'evidence': <dynamic>[],
      'history': <dynamic>[],
      ..._audit(fieldOfficer),
    };
    _liveRows(s, 'customers').add({
      'id': c['customerId'],
      'name': c['farmer'],
      'contact': c['contact'],
      ..._audit(u),
    });
    _history(c, fieldOfficer, 'Complaint registered');
    _liveRows(s, 'complaints').add(c);
  }
  return s;
}

Json _snapshot(Json s, Json u) {
  final st = <String, dynamic>{
    for (final k in ['products', 'batches', 'production', 'qc', 'dealers'])
      k: _deepCopy({'v': s[k]})['v'],
  };
  st['me'] = _publicUser(u);
  st['users'] = u['role'] == 'Admin'
      ? _rows(s, 'users').map(_publicUser).toList()
      : [];
  st['participants'] = _rows(s, 'users')
      .where((x) => x['active'] == true && _inv.contains(x['role']))
      .map((x) => {'id': x['id'], 'name': x['name'], 'role': x['role']})
      .toList();
  st['assignees'] = _investigate.contains(u['role'])
      ? _rows(s, 'users')
            .where(
              (x) => x['active'] == true && _investigate.contains(x['role']),
            )
            .map((x) => {'id': x['id'], 'name': x['name'], 'role': x['role']})
            .toList()
      : [];
  st['complaints'] = _rows(
    s,
    'complaints',
  ).where((c) => _visibleComplaint(u, c)).toList();
  st['customers'] = _isStaff(u) ? _rows(s, 'customers') : [];
  st['inventory'] = _rows(s, 'inventory')
      .where(
        (x) =>
            _inv.contains(u['role']) && _allowedLocation(u, '${x['location']}'),
      )
      .toList();
  st['transactions'] = _rows(s, 'transactions')
      .where(
        (x) =>
            _isStaff(u) ||
            (_inv.contains(u['role']) &&
                (x['source'] == u['id'] || x['destination'] == u['id'])),
      )
      .toList();
  return st;
}

Json _trace(Json s, Json u, String key) {
  final b = _batchLookup(s, key);
  final p = _find(s, 'products', b['productId']);
  final tx = _rows(s, 'transactions')
      .where(
        (x) =>
            x['batchId'] == b['id'] &&
            (_isStaff(u) ||
                x['source'] == u['id'] ||
                x['destination'] == u['id']),
      )
      .toList();
  return {
    'batch': b,
    'product': p,
    'production': _rows(
      s,
      'production',
    ).where((x) => x['batchId'] == b['id']).toList(),
    'qc': _rows(s, 'qc').where((x) => x['batchId'] == b['id']).toList(),
    'transactions': tx,
    'dealers': _rows(s, 'dealers')
        .where(
          (x) => tx.any(
            (t) =>
                x['userId'] == t['source'] || x['userId'] == t['destination'],
          ),
        )
        .toList(),
  };
}

Json _upsert(
  Json s,
  Json u,
  String table,
  Json d,
  List<(String, int, bool)> fields,
  Set<String> roleSet,
  String prefix,
) {
  _can(u, roleSet);
  final old = d['id'] != null && '${d['id']}'.isNotEmpty
      ? _find(s, table, d['id'])
      : null;
  final row = <String, dynamic>{
    for (final (key, limit, required) in fields)
      key: _txt(d, key, limit, required),
  };
  if (old != null) {
    old.addAll(row);
    old.addAll(_audit(u, old));
    return old;
  }
  row['id'] = _ident(prefix);
  row.addAll(_audit(u));
  _liveRows(s, table).add(row);
  return row;
}

/// Validates complaint evidence and returns (metadata, files to write).
/// Photos are stored as files in the local `evidence/` folder.
(List<Json>, List<Json>) _prepareEvidence(Json d) {
  final files = d['evidence'] ?? const [];
  _require(
    files is List && files.length <= maxEvidenceFiles,
    'Select up to $maxEvidenceFiles photographs.',
  );
  final metadata = <Json>[];
  final documents = <Json>[];
  for (final f in files as List) {
    _require(f is Map, 'Invalid evidence file.');
    final file = Map<String, dynamic>.from(f as Map);
    final name = _txt(file, 'name', 180).split('/').last.split('\\').last;
    List<int> raw;
    try {
      raw = base64Decode('${file['data'] ?? ''}');
    } on FormatException {
      throw ApiException('Invalid encoded evidence.', 400);
    }
    _require(
      raw.isNotEmpty && raw.length <= maxEvidenceBytes,
      'Each image must be at most 3 MB.',
    );
    final mime =
        raw.length >= 3 && raw[0] == 0xFF && raw[1] == 0xD8 && raw[2] == 0xFF
        ? 'image/jpeg'
        : raw.length >= 8 &&
              raw[0] == 0x89 &&
              raw[1] == 0x50 &&
              raw[2] == 0x4E &&
              raw[3] == 0x47
        ? 'image/png'
        : raw.length >= 12 &&
              String.fromCharCodes(raw.sublist(0, 4)) == 'RIFF' &&
              String.fromCharCodes(raw.sublist(8, 12)) == 'WEBP'
        ? 'image/webp'
        : '';
    _require(
      mime.isNotEmpty,
      'Only JPEG, PNG, and WebP photographs are accepted.',
    );
    final id = _ident('EVD');
    metadata.add({
      'id': id,
      'name': name,
      'mime': mime,
      'size': raw.length,
      'uploadedAt': _now(),
    });
    documents.add({
      'id': id,
      'name': name,
      'mime': mime,
      'size': raw.length,
      'data': base64Encode(raw),
      'uploadedAt': _now(),
    });
  }
  return (metadata, documents);
}

/// Port of backend/server.py `op()`. Returns the result row; evidence
/// documents prepared for a complaint are returned via [evidenceDocs].
Json _op(Json s, Json u, Json d, List<Json> evidenceDocs) {
  final action = _txt(d, 'action', 60);
  switch (action) {
    case 'user':
      _can(u, {'Admin'});
      final old = d['id'] != null && '${d['id']}'.isNotEmpty
          ? _find(s, 'users', d['id'])
          : null;
      final email = _txt(d, 'email', 200).toLowerCase();
      _require(
        email.contains('@') && email.split('@').last.contains('.'),
        'Enter a valid email.',
      );
      _require(
        !_rows(
          s,
          'users',
        ).any((x) => x['email'] == email && x['id'] != old?['id']),
        'Email is already registered.',
        409,
      );
      final role = _txt(d, 'role');
      _require(_roles.contains(role), 'Invalid role.');
      final active = d['active'] ?? true;
      _require(active is bool, 'Invalid account status.');
      _require(
        old == null ||
            old['id'] != u['id'] ||
            (role == 'Admin' && active == true),
        'You cannot deactivate or demote your own administrator account.',
      );
      // Local accounts: admin sets the password for a new user and may
      // reset it when editing. Only the salted hash is stored.
      final row = <String, dynamic>{
        'name': _txt(d, 'name', 100),
        'email': email,
        'role': role,
        'active': active,
      };
      final password = _txt(d, 'password', 200, old == null);
      if (password.isNotEmpty) {
        _require(
          password.length >= 8,
          'Password must be at least 8 characters.',
        );
        row['password'] = _hashPassword(password);
      }
      if (old != null) {
        old.addAll(row);
        old.addAll(_audit(u, old));
        return _publicUser(old);
      }
      row['id'] = _ident('USR');
      row.addAll(_audit(u));
      _liveRows(s, 'users').add(row);
      return _publicUser(row);
    case 'product':
      return _upsert(
        s,
        u,
        'products',
        d,
        [
          ('name', 120, true),
          ('category', 80, true),
          ('description', 1000, true),
        ],
        {'Admin', 'Production'},
        'PRD',
      );
    case 'batch':
      _can(u, {'Admin', 'Production'});
      final p = _find(s, 'products', _txt(d, 'productId'));
      final old = d['id'] != null && '${d['id']}'.isNotEmpty
          ? _find(s, 'batches', d['id'])
          : null;
      final num = _txt(d, 'number', 80).toUpperCase();
      _require(
        !_rows(s, 'batches').any(
          (x) => '${x['number']}'.toUpperCase() == num && x['id'] != old?['id'],
        ),
        'Duplicate batch number.',
        409,
      );
      _require(
        old == null || old['productId'] == p['id'],
        'Cannot change the product of an existing batch.',
      );
      final row = <String, dynamic>{
        'number': num,
        'productId': p['id'],
        'productionDate': _date(d, 'productionDate'),
        'details': _txt(d, 'details', 1000),
      };
      if (old != null) {
        old.addAll(row);
        old.addAll(_audit(u, old));
        return old;
      }
      row['id'] = _ident('BAT');
      row['initialStock'] = 0;
      row.addAll(_audit(u));
      _liveRows(s, 'batches').add(row);
      return row;
    case 'production':
    case 'qc':
      _can(
        u,
        action == 'production' ? {'Admin', 'Production'} : {'Admin', 'QC'},
      );
      final b = _find(s, 'batches', _txt(d, 'batchId'));
      final old = d['id'] != null && '${d['id']}'.isNotEmpty
          ? _find(s, action, d['id'])
          : null;
      final row = <String, dynamic>{
        'batchId': b['id'],
        'date': _date(d, 'date'),
      };
      _require(
        '${row['date']}'.compareTo('${b['productionDate']}') >= 0,
        'Record date cannot precede production date.',
      );
      if (action == 'production') {
        row['details'] = _txt(d, 'details', 1000);
        row['rawMaterial'] = _txt(d, 'rawMaterial', 300, false);
      } else {
        final status = _txt(d, 'status');
        _require(
          ['Pass', 'Fail', 'Pending'].contains(status),
          'Invalid QC status.',
        );
        row['test'] = _txt(d, 'test');
        row['measurement'] = _txt(d, 'measurement');
        row['status'] = status;
        row['remarks'] = _txt(d, 'remarks', 1000, false);
      }
      if (old != null) {
        old.addAll(row);
        old.addAll(_audit(u, old));
        return old;
      }
      row['id'] = _ident(action == 'production' ? 'PRO' : 'QC');
      row.addAll(_audit(u));
      _liveRows(s, action).add(row);
      return row;
    case 'dealer':
      _can(u, {'Admin', 'Sales / Dispatch'});
      final participant = _find(s, 'users', _txt(d, 'userId'));
      _require(
        {
          'Dealer',
          'Distributor',
          'Sub-distributor',
        }.contains(participant['role']),
        'Select a distribution participant.',
      );
      final old = d['id'] != null && '${d['id']}'.isNotEmpty
          ? _find(s, 'dealers', d['id'])
          : null;
      _require(
        !_rows(
          s,
          'dealers',
        ).any((x) => x['userId'] == participant['id'] && x['id'] != old?['id']),
        'Participant already has a dealer record.',
      );
      final row = <String, dynamic>{
        'name': _txt(d, 'name'),
        'location': _txt(d, 'location'),
        'phone': _txt(d, 'phone'),
        'userId': participant['id'],
      };
      if (old != null) {
        old.addAll(row);
        old.addAll(_audit(u, old));
        return old;
      }
      row['id'] = _ident('DLR');
      row.addAll(_audit(u));
      _liveRows(s, 'dealers').add(row);
      return row;
    case 'transaction':
      _can(u, _inv);
      final kind = _txt(d, 'kind');
      _require(
        ['Initial stock', 'Dispatch', 'Receipt', 'Sale'].contains(kind),
        'Invalid transaction type.',
      );
      final ref = _txt(d, 'reference', 80).toUpperCase();
      _require(
        !_rows(s, 'transactions').any((x) => x['reference'] == ref),
        'Duplicate transaction reference.',
        409,
      );
      final b = _batchLookup(s, _txt(d, 'batchId'));
      final q = _positive(d, 'quantity');
      final day = _date(d, 'date');
      _require(
        day.compareTo('${b['productionDate']}') >= 0,
        'Transaction date cannot precede production.',
      );
      var source = _txt(d, 'source', 100, false);
      var dest = _txt(d, 'destination', 100, false);
      var dispatchRef = '';
      if (kind == 'Initial stock') {
        _can(u, {'Admin', 'Production'});
        _require(
          (b['initialStock'] as num? ?? 0) == 0,
          'Initial stock has already been recorded.',
          409,
        );
        source = '';
        dest = 'factory';
        b['initialStock'] = q;
        b.addAll(_audit(u, b));
        _adjust(s, '${b['id']}', dest, q, u);
      } else if (kind == 'Dispatch') {
        _require(
          _allowedLocation(u, source),
          "You cannot dispatch from another participant's inventory.",
          403,
        );
        _require(
          source != dest && dest != 'factory',
          'Choose a different receiving participant.',
        );
        final receiver = _find(s, 'users', dest);
        _require(
          receiver['active'] == true &&
              {
                'Distributor',
                'Sub-distributor',
                'Dealer',
              }.contains(receiver['role']),
          'Invalid receiving participant.',
        );
        _adjust(s, '${b['id']}', source, -q, u);
      } else if (kind == 'Receipt') {
        dispatchRef = _txt(d, 'dispatchReference', 80).toUpperCase();
        Json? dispatch;
        for (final x in _rows(s, 'transactions')) {
          if (x['reference'] == dispatchRef && x['kind'] == 'Dispatch') {
            dispatch = x;
            break;
          }
        }
        _require(dispatch != null, 'Dispatch reference not found.', 404);
        final dsp = dispatch!;
        _require(
          dsp['batchId'] == b['id'],
          'Dispatch belongs to a different batch.',
        );
        source = '${dsp['source']}';
        dest = '${dsp['destination']}';
        _require(
          _allowedLocation(u, dest),
          'You cannot receive for another participant.',
          403,
        );
        _require(
          day.compareTo('${dsp['date']}') >= 0,
          'Receipt date cannot precede dispatch.',
        );
        final received = _rows(s, 'transactions')
            .where((x) => x['dispatchReference'] == dispatchRef)
            .fold<num>(0, (sum, x) => sum + (x['quantity'] as num));
        _require(
          q <= (((dsp['quantity'] as num) - received) * 1000).round() / 1000,
          'Receipt exceeds outstanding dispatched quantity.',
          409,
        );
        _adjust(s, '${b['id']}', dest, q, u);
      } else {
        _can(u, {'Admin', 'Dealer'});
        _require(
          _allowedLocation(u, source),
          "Cannot sell another participant's stock.",
          403,
        );
        _require(
          source != 'factory' && _find(s, 'users', source)['role'] == 'Dealer',
          'Sale must be from a dealer.',
        );
        dest = _txt(d, 'destination', 150);
        _adjust(s, '${b['id']}', source, -q, u);
      }
      final row = <String, dynamic>{
        'id': _ident('TX'),
        'reference': ref,
        'kind': kind,
        'batchId': b['id'],
        'quantity': q,
        'source': source,
        'destination': dest,
        'dispatchReference': dispatchRef,
        'date': day,
        'notes': _txt(d, 'notes', 500, false),
        ..._audit(u),
      };
      _liveRows(s, 'transactions').add(row);
      return row;
    case 'complaint':
      _can(u, _register);
      final b = _batchLookup(s, _txt(d, 'batchId'));
      _require(
        _txt(d, 'productId') == b['productId'],
        'Selected product does not match batch.',
      );
      final farmer = _txt(d, 'farmer', 120);
      final contact = _txt(d, 'contact', 120);
      final dealer = _txt(d, 'dealerId', 100, false);
      if (dealer.isNotEmpty) _find(s, 'dealers', dealer);
      Json? customer;
      for (final row in _liveRows(s, 'customers')) {
        final x = row as Json;
        if ('${x['name']}'.toLowerCase() == farmer.toLowerCase() &&
            x['contact'] == contact) {
          customer = x;
          break;
        }
      }
      if (customer == null) {
        customer = {
          'id': _ident('CUS'),
          'name': farmer,
          'contact': contact,
          ..._audit(u),
        };
        _liveRows(s, 'customers').add(customer);
      }
      final appDate = _date(d, 'applicationDate');
      _require(
        appDate.compareTo('${b['productionDate']}') >= 0,
        'Application date cannot precede batch production.',
      );
      final season = _txt(d, 'season');
      _require(
        ['Rabi', 'Kharif', 'Other'].contains(season),
        'Select a season.',
      );
      final (evidenceMeta, docs) = _prepareEvidence(d);
      evidenceDocs.addAll(docs);
      final row = <String, dynamic>{
        'id': _ident('CMP'),
        'customerId': customer['id'],
        'farmer': farmer,
        'contact': contact,
        'productId': b['productId'],
        'batchId': b['id'],
        'crop': _txt(d, 'crop', 100),
        'location': _txt(d, 'location', 150),
        'dealerId': dealer,
        'source': _txt(d, 'source', 150),
        'dose': _positive(d, 'dose'),
        'unit': _txt(d, 'unit', 40),
        'applicationDate': appDate,
        'method': _txt(d, 'method', 120),
        'season': season,
        'description': _txt(d, 'description', 2000),
        'status': 'Submitted',
        'assignee': '',
        'findings': '',
        'correctiveAction': '',
        'resolution': '',
        'history': <dynamic>[],
        'evidence': evidenceMeta,
        ..._audit(u),
      };
      _history(row, u, 'Complaint registered');
      _liveRows(s, 'complaints').add(row);
      return row;
    case 'investigation':
      _can(u, _investigate);
      final c = _find(s, 'complaints', _txt(d, 'id'));
      final event = _txt(d, 'event');
      switch (event) {
        case 'Assign':
          _require(
            [
              'Submitted',
              'Assigned',
              'Reopened',
              'Under investigation',
            ].contains(c['status']),
            'Closed complaints must be reopened first.',
          );
          final a = _find(s, 'users', _txt(d, 'assignee'));
          _require(
            a['active'] == true && _investigate.contains(a['role']),
            'Invalid investigator.',
          );
          c['assignee'] = a['id'];
          if (c['status'] != 'Under investigation') c['status'] = 'Assigned';
          _history(c, u, 'Assigned', {'assignee': a['name']});
        case 'Findings':
          _require(
            !['Resolved', 'Closed'].contains(c['status']),
            'Reopen the complaint before changing findings.',
          );
          c['findings'] = _txt(d, 'findings', 3000);
          c['status'] = 'Under investigation';
          _history(c, u, 'Findings recorded', {'details': c['findings']});
        case 'Corrective action':
          _require(
            !['Resolved', 'Closed'].contains(c['status']),
            'Reopen the complaint first.',
          );
          c['correctiveAction'] = _txt(d, 'correctiveAction', 2000);
          _history(c, u, event, {'details': c['correctiveAction']});
        case 'Status':
          final st = _txt(d, 'status');
          const transitions = {
            'Submitted': {'Under investigation'},
            'Assigned': {'Under investigation'},
            'Reopened': {'Under investigation'},
            'Resolved': {'Closed'},
          };
          _require(
            (transitions[c['status']] ?? const <String>{}).contains(st),
            'Invalid transition. Use Assign, Resolve or Reopen where applicable.',
          );
          final oldStatus = c['status'];
          c['status'] = st;
          _history(c, u, 'Status changed', {'details': '$oldStatus → $st'});
        case 'Resolve':
          _require(
            c['status'] == 'Under investigation' &&
                '${c['findings'] ?? ''}'.isNotEmpty,
            'Record investigation findings before resolution.',
          );
          c['resolution'] = _txt(d, 'resolution', 2500);
          c['status'] = 'Resolved';
          _history(c, u, 'Resolved', {'details': c['resolution']});
        case 'Reopen':
          _require(
            ['Resolved', 'Closed'].contains(c['status']),
            'Only resolved or closed complaints can be reopened.',
          );
          final reason = _txt(d, 'reason', 1000);
          c['status'] = 'Reopened';
          _history(c, u, 'Reopened', {'details': reason});
        default:
          throw ApiException('Unknown investigation action.', 400);
      }
      return c;
    default:
      throw ApiException('Unknown operation.', 404);
  }
}

/// Offline, on-phone implementation of the old backend API surface.
///
/// [storageDir] can be injected in tests; on a phone it defaults to
/// `<app documents>/van_vgreen_offline/`.
class Api {
  Api({Directory? storageDir}) : _injectedDir = storageDir;

  final Directory? _injectedDir;

  /// Kept for UI compatibility with the old HTTP client; holds the signed-in
  /// user id. It is not a server token.
  String token = '';

  Json? _state;
  String? _currentUserId;
  Directory? _dir;

  Future<Directory> _storageDir() async {
    if (_dir != null) return _dir!;
    final base =
        _injectedDir ??
        Directory(
          '${(await getApplicationDocumentsDirectory()).path}'
          '/van_vgreen_offline',
        );
    await base.create(recursive: true);
    await Directory('${base.path}/evidence').create(recursive: true);
    _dir = base;
    return base;
  }

  Future<File> _stateFile() async =>
      File('${(await _storageDir()).path}/state.json');

  /// Loads state from disk, seeding fictional demo data on first launch.
  /// A corrupt state file is backed up beside the original and replaced
  /// with a fresh seed rather than crashing the exhibition demo.
  Future<Json> _load() async {
    if (_state != null) return _state!;
    final file = await _stateFile();
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        final state = Map<String, dynamic>.from(decoded as Map);
        for (final table in _tables) {
          _liveRows(state, table);
        }
        _state = state;
        return state;
      } catch (_) {
        final backup = File(
          '${file.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}',
        );
        try {
          await file.rename(backup.path);
        } catch (_) {
          // If even the backup rename fails, seeding below still proceeds;
          // the atomic save will replace the unreadable file.
        }
      }
    }
    _state = _seed();
    await _save(_state!);
    return _state!;
  }

  /// Atomic save: write a temp file in the same folder, flush, then rename
  /// over state.json so a crash mid-write cannot corrupt saved data.
  Future<void> _save(Json state) async {
    final file = await _stateFile();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(state), flush: true);
    try {
      await temp.rename(file.path);
    } on FileSystemException {
      // Some platforms refuse rename-over-existing; fall back safely.
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
    }
  }

  Json _currentUser(Json state) {
    final id = _currentUserId;
    if (id == null) throw ApiException('Please sign in again.', 401);
    Json? user;
    for (final row in _liveRows(state, 'users')) {
      final candidate = row as Json;
      if (candidate['id'] == id) {
        user = candidate;
        break;
      }
    }
    if (user == null || user['active'] != true) {
      throw ApiException('Account is inactive.', 401);
    }
    return user;
  }

  Future<dynamic> request(String path, {Map<String, dynamic>? body}) async {
    try {
      final uri = Uri.parse(path);
      switch (uri.path) {
        case '/login':
          return await _login(body ?? {});
        case '/logout':
          _currentUserId = null;
          token = '';
          return {'message': 'Signed out'};
        case '/snapshot':
          final state = await _load();
          return _snapshot(state, _currentUser(state));
        case '/trace':
          final state = await _load();
          return _trace(
            state,
            _currentUser(state),
            uri.queryParameters['key'] ?? '',
          );
        case '/evidence':
          return await _evidence(uri.queryParameters['id'] ?? '');
        case '/operation':
          return await _operation(body ?? {});
        case '/reset':
          await resetDemoData();
          return {'message': 'Demo data reset'};
        default:
          throw ApiException('Endpoint not found.', 404);
      }
    } on ApiException {
      rethrow;
    } on FileSystemException {
      throw ApiException(
        'Could not save data on this phone. Check available storage.',
        0,
      );
    } catch (_) {
      throw ApiException(
        'Operation failed. No success was recorded; retry.',
        0,
      );
    }
  }

  Future<Json> _login(Json body) async {
    final email = _txt(body, 'email', 200).toLowerCase();
    final password = _txt(body, 'password', 200);
    final state = await _load();
    Json? user;
    for (final row in _liveRows(state, 'users')) {
      final candidate = row as Json;
      if ('${candidate['email']}'.toLowerCase() == email) {
        user = candidate;
        break;
      }
    }
    if (user == null ||
        user['active'] != true ||
        !_verifyPassword(password, '${user['password'] ?? ''}')) {
      throw ApiException('Invalid credentials or inactive account.', 401);
    }
    _currentUserId = '${user['id']}';
    token = _currentUserId!;
    return {'token': token, 'user': _publicUser(user)};
  }

  Future<Json> _operation(Json body) async {
    final state = await _load();
    final user = _currentUser(state);
    // Mutate a deep copy; only replace + persist on full success, so a
    // rejected operation (duplicate reference, insufficient stock, ...)
    // leaves saved data untouched.
    final working = _deepCopy(state);
    final workingUser = _find(working, 'users', user['id']);
    final evidenceDocs = <Json>[];
    final result = _op(working, workingUser, _deepCopy(body), evidenceDocs);
    final written = <File>[];
    try {
      final dir = await _storageDir();
      for (final doc in evidenceDocs) {
        final file = File('${dir.path}/evidence/${doc['id']}.bin');
        await file.writeAsBytes(base64Decode('${doc['data']}'), flush: true);
        written.add(file);
      }
      await _save(working);
    } catch (_) {
      for (final file in written) {
        try {
          await file.delete();
        } catch (_) {}
      }
      rethrow;
    }
    _state = working;
    return _deepCopy(result);
  }

  Future<Json> _evidence(String id) async {
    final state = await _load();
    final user = _currentUser(state);
    Json? meta;
    for (final complaint in _rows(state, 'complaints')) {
      if (!_visibleComplaint(user, complaint)) continue;
      for (final e in (complaint['evidence'] as List?) ?? const []) {
        if (e is Map && e['id'] == id) {
          meta = Map<String, dynamic>.from(e);
        }
      }
    }
    _require(meta != null, 'Evidence not found or access denied.', 403);
    final dir = await _storageDir();
    final file = File('${dir.path}/evidence/$id.bin');
    _require(await file.exists(), 'Evidence not found.', 404);
    return {
      'mime': meta!['mime'],
      'data': base64Encode(await file.readAsBytes()),
    };
  }

  /// Exhibition rehearsal reset: wipe saved state + evidence photos on this
  /// phone and re-seed the fictional demo data. Signs the current user out.
  Future<void> resetDemoData() async {
    final dir = await _storageDir();
    final evidenceDir = Directory('${dir.path}/evidence');
    if (await evidenceDir.exists()) {
      await evidenceDir.delete(recursive: true);
    }
    await evidenceDir.create(recursive: true);
    _state = _seed();
    _currentUserId = null;
    token = '';
    await _save(_state!);
  }
}
