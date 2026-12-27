import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:van_vgreen/api.dart';

void main() {
  late Directory dir;
  late Api api;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('van_vgreen_offline_test_');
    api = Api(storageDir: dir);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> login(String email, [String password = 'Demo@123']) async {
    final result = await api.request(
      '/login',
      body: {'email': email, 'password': password},
    );
    expect(result['user']['email'], email);
  }

  test(
    'seed, login, trace, stock, complaint, evidence, persistence, reset',
    () async {
      // Wrong password is rejected; correct demo login seeds on first launch.
      await expectLater(
        api.request(
          '/login',
          body: {'email': 'admin@vgreen.local', 'password': 'wrong-pass'},
        ),
        throwsA(isA<ApiException>()),
      );
      await login('admin@vgreen.local');

      final snapshot = await api.request('/snapshot') as Map<String, dynamic>;
      expect((snapshot['users'] as List).length, 11);
      expect((snapshot['products'] as List).length, 3);
      expect(
        (snapshot['batches'] as List).map((b) => b['number']),
        containsAll(['VG-2026-101', 'VG-2026-102', 'VG-2026-103']),
      );
      expect((snapshot['complaints'] as List).length, 4);
      // Passwords are never exposed in snapshots.
      expect(
        (snapshot['users'] as List).every((u) => !u.containsKey('password')),
        isTrue,
      );

      final trace =
          await api.request('/trace?key=vg%3Abatch%3ABAT-001')
              as Map<String, dynamic>;
      expect(trace['batch']['number'], 'VG-2026-101');
      expect(trace['product']['name'], 'VGreen Growth Plus');

      // Admin creates a product and a new local user with a password.
      final product =
          await api.request(
                '/operation',
                body: {
                  'action': 'product',
                  'name': 'Exhibition Test Product',
                  'category': 'Fertilizer',
                  'description': 'Created in offline logic test.',
                },
              )
              as Map<String, dynamic>;
      await api.request(
        '/operation',
        body: {
          'action': 'user',
          'name': 'Exhibition Officer',
          'email': 'officer@example.com',
          'role': 'Field Team',
          'active': true,
          'password': 'Exhibit@123',
        },
      );
      await api.request('/logout', body: {});
      await login('officer@example.com', 'Exhibit@123');

      // Role check: Field Team cannot create products.
      await expectLater(
        api.request(
          '/operation',
          body: {
            'action': 'product',
            'name': 'Blocked Product',
            'category': 'Fertilizer',
            'description': 'Must be rejected.',
          },
        ),
        throwsA(predicate((e) => e is ApiException && e.status == 403)),
      );

      // Complaint with a tiny JPEG evidence photo.
      final jpeg = base64Encode([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final complaint =
          await api.request(
                '/operation',
                body: {
                  'action': 'complaint',
                  'farmer': 'Test Grower',
                  'contact': '0300-0000000',
                  'productId': 'PRD-001',
                  'batchId': 'BAT-001',
                  'crop': 'Wheat',
                  'location': 'Mianwali',
                  'dealerId': 'DLR-001',
                  'source': 'Green Fields Dealer',
                  'dose': 2.5,
                  'unit': 'kg/acre',
                  'applicationDate': '2026-12-20',
                  'method': 'Broadcast',
                  'season': 'Rabi',
                  'description': 'Offline exhibition test complaint.',
                  'evidence': [
                    {'name': 'field.jpg', 'data': jpeg},
                  ],
                },
              )
              as Map<String, dynamic>;
      expect(complaint['status'], 'Submitted');
      final evidenceId = (complaint['evidence'] as List).first['id'];
      final evidence =
          await api.request('/evidence?id=$evidenceId') as Map<String, dynamic>;
      expect(evidence['mime'], 'image/jpeg');
      expect(evidence['data'], jpeg);

      // Investigation lifecycle as QC.
      await api.request('/logout', body: {});
      await login('qc@vgreen.local');
      await api.request(
        '/operation',
        body: {
          'action': 'investigation',
          'id': complaint['id'],
          'event': 'Findings',
          'findings': 'Checked batch and field records in test.',
        },
      );
      final resolved =
          await api.request(
                '/operation',
                body: {
                  'action': 'investigation',
                  'id': complaint['id'],
                  'event': 'Resolve',
                  'resolution': 'Resolved in offline test.',
                },
              )
              as Map<String, dynamic>;
      expect(resolved['status'], 'Resolved');

      // Stock sale as dealer reduces dealer balance 100 -> 90 for BAT-001.
      await api.request('/logout', body: {});
      await login('dealer@vgreen.local');
      await api.request(
        '/operation',
        body: {
          'action': 'transaction',
          'kind': 'Sale',
          'batchId': 'BAT-001',
          'source': 'USR-008',
          'destination': 'Test customer',
          'quantity': 10,
          'reference': 'SALE-TEST-1',
          'date': '2026-12-20',
          'notes': 'Offline test sale',
        },
      );
      final dealerSnapshot =
          await api.request('/snapshot') as Map<String, dynamic>;
      final dealerStock = (dealerSnapshot['inventory'] as List).firstWhere(
        (x) => x['batchId'] == 'BAT-001' && x['location'] == 'USR-008',
      );
      expect(dealerStock['quantity'], 90);

      // Persistence: a fresh Api over the same folder sees saved data.
      final reopened = Api(storageDir: dir);
      await reopened.request(
        '/login',
        body: {'email': 'admin@vgreen.local', 'password': 'Demo@123'},
      );
      final reopenedSnapshot =
          await reopened.request('/snapshot') as Map<String, dynamic>;
      expect(
        (reopenedSnapshot['products'] as List).any(
          (p) => p['id'] == product['id'],
        ),
        isTrue,
      );
      expect((reopenedSnapshot['complaints'] as List).length, 5);
      expect(
        await File('${dir.path}/evidence/$evidenceId.bin').exists(),
        isTrue,
      );

      // Reset restores seed and removes evidence files.
      await reopened.resetDemoData();
      await reopened.request(
        '/login',
        body: {'email': 'admin@vgreen.local', 'password': 'Demo@123'},
      );
      final resetSnapshot =
          await reopened.request('/snapshot') as Map<String, dynamic>;
      expect((resetSnapshot['products'] as List).length, 3);
      expect((resetSnapshot['complaints'] as List).length, 4);
      expect(
        await File('${dir.path}/evidence/$evidenceId.bin').exists(),
        isFalse,
      );
    },
  );
}
