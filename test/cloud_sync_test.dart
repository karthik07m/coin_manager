import 'dart:convert';
import 'dart:io';

import 'package:coin_manager/db/category_db_helper.dart';
import 'package:coin_manager/db/monthly_budget_db_helper.dart';
import 'package:coin_manager/db/transaction_db_helper.dart';
import 'package:coin_manager/models/transaction.dart' as model;
import 'package:coin_manager/services/cloud_sync_service.dart';
import 'package:coin_manager/screens/cloud_sync_screen.dart';
import 'package:flutter/material.dart' show MaterialApp, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _P extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _P(this.d);
  final String d;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
}

/// Just enough of Supabase's REST API for sync: `sync_rows` upsert and
/// cursor reads. Rows written here directly stand in for another device.
class _FakeCloud {
  final rows = <String, Map<String, dynamic>>{}; // 'tbl|k' -> row
  int _clock = 0;
  int posts = 0;
  bool failDelete = false;

  String _ts() =>
      DateTime.utc(2026).add(Duration(seconds: ++_clock)).toIso8601String();

  void put(String tbl, String k, Map<String, dynamic>? data,
      {bool deleted = false}) {
    rows['$tbl|$k'] = {
      'tbl': tbl, 'k': k, 'data': data, 'deleted': deleted, 'synced_at': _ts()
    };
  }

  Map<String, dynamic>? get(String tbl, String k) => rows['$tbl|$k'];

  Future<http.Response> handle(http.Request req) async {
    final q = req.url.queryParameters;
    if (req.method == 'GET') {
      final after = q['synced_at']?.substring(3);
      final list = rows.values
          .where((r) => after == null || (r['synced_at'] as String).compareTo(after) > 0)
          .toList()
        ..sort((a, b) => (a['synced_at'] as String).compareTo(b['synced_at'] as String));
      final limit = int.parse(q['limit'] ?? '1000');
      if (q['tbl'] != null) {
        final n = list.where((r) =>
            r['deleted'] == false && q['tbl']!.contains('${r['tbl']}')).length;
        return http.Response('[]', 200, headers: {'content-range': '*/$n'});
      }
      return http.Response(jsonEncode(list.take(limit).toList()), 200);
    }
    if (req.url.path.endsWith('/rpc/delete_my_account')) {
      if (failDelete) return http.Response('{"message":"no"}', 500);
      rows.clear();
      return http.Response('', 204);
    }
    posts++;
    for (final r in (jsonDecode(req.body) as List).cast<Map<String, dynamic>>()) {
      expect(r['user_id'], 'user-1');
      put(r['tbl'], r['k'], r['data'], deleted: r['deleted']);
    }
    return http.Response('', 201);
  }
}

String _jwt() {
  String b(Map m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b({'alg': 'none'})}.${b({'sub': 'user-1', 'email': 'me@example.com'})}.x';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tmp;
  late _FakeCloud cloud;
  late final sync = CloudSyncService.instance;
  var remoteChanges = 0;
  late Map<String, dynamic> coffeeRow; // as the first upload sent it

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('cloud_sync');
    PathProviderPlatform.instance = _P(tmp.path);
    await databaseFactory.setDatabasesPath(tmp.path);
    await MonthlyBudgetDBHelper().openInMemoryDatabaseForTests();
    SharedPreferences.setMockInitialValues({
      'currencyCode': 'INR',
      'sync_access_token': _jwt(),
      'sync_refresh_token': 'r',
      'sync_expires_at': 1 << 40,
      'sync_user_id': 'user-1',
    });
    cloud = _FakeCloud();
    sync.httpClient = MockClient(cloud.handle);
    sync.onRemoteChange = () => remoteChanges++;
    await sync.load();
  });

  tearDownAll(() => tmp.delete(recursive: true));

  final txDb = TransactionDBHelper();
  Future<Map<String, Object?>?> tx(String id) async {
    final r = await (await txDb.database)
        .query('transactions', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  test('timer syncs never run the first sync on their own', () async {
    await sync.sync();
    expect(cloud.rows, isEmpty);
    expect(sync.neverSynced, isTrue);
  });

  test('first sync onto an empty account uploads this device', () async {
    await txDb.insertTransaction(model.Transaction.createNew(
      id: 'coffee', title: 'Coffee', amount: 4.5, categoryId: 1,
      accountId: 1, date: DateTime(2026, 12, 1), isExpense: true,
    ));
    await sync.sync(first: true);
    expect(sync.lastError, isNull);
    coffeeRow = Map.of(cloud.get('transactions', 'coffee')!['data']);
    expect(coffeeRow['amount'], 4.5);
    expect(cloud.get('accounts', '1'), isNotNull);
    expect(cloud.get('categories', '1'), isNotNull);
    expect(cloud.get('_prefs', 'currencyCode')!['data'], {'v': 'INR'});
  });

  test('a sync with nothing new sends nothing (no echo loop)', () async {
    cloud.posts = 0;
    await sync.sync();
    await sync.sync();
    expect(cloud.posts, 0);
  });

  test('changes from another device land here', () async {
    remoteChanges = 0;
    cloud.put('transactions', 'coffee', {...coffeeRow, 'amount': 6});
    cloud.put('budget_totals', '2026-12',
        {'month_key': '2026-12', 'total_amount': 900.0, 'scope': null});
    cloud.put('categories', '2', {'id': 2}, deleted: true);
    cloud.put('_prefs', 'currencyCode', {'v': 'USD'});

    cloud.posts = 0;
    await sync.sync();
    expect(sync.lastError, isNull);
    expect((await tx('coffee'))!['amount'], 6.0);
    expect(await MonthlyBudgetDBHelper().getTotalBudget('2026-12'), 900.0);
    final cats = await DBHelper().getAllCategories();
    expect(cats.any((c) => c['id'] == 2), isFalse);
    expect((await SharedPreferences.getInstance()).getString('currencyCode'), 'USD');
    expect(remoteChanges, 1);
    expect(cloud.posts, 0, reason: 'applying a pull must not push it back');
  });

  test('local edits and deletes go up', () async {
    await (await txDb.database).update('transactions', {'title': 'Latte'},
        where: 'id = ?', whereArgs: ['coffee']);
    await MonthlyBudgetDBHelper().setBudget('Food', '2026-12', 300);
    await sync.sync();
    expect(cloud.get('transactions', 'coffee')!['data']['title'], 'Latte');
    final food = cloud.get('budget_values', 'Food|2026-12')!['data'];
    expect(food['amount'], 300.0);
    expect(food.containsKey('id'), isFalse,
        reason: 'budget rows sync by category+month, not the local id');

    await txDb.deleteTransaction('coffee');
    await sync.sync();
    final row = cloud.get('transactions', 'coffee')!;
    expect(row['deleted'], isTrue);
    expect(row['data'], {'id': 'coffee'});
  });

  test('signing in to an account with data replaces this device', () async {
    await sync.signOut();
    SharedPreferences.setMockInitialValues({
      'sync_access_token': _jwt(),
      'sync_refresh_token': 'r',
      'sync_expires_at': 1 << 40,
      'sync_user_id': 'user-1',
    });
    await sync.load();
    await txDb.insertTransaction(model.Transaction.createNew(
      id: 'local-only', title: 'Mine', amount: 1, categoryId: 1,
      accountId: 1, date: DateTime(2026, 12, 2), isExpense: true,
    ));
    cloud.put('transactions', 'from-web',
        {...coffeeRow, 'id': 'from-web', 'title': 'Web', 'amount': 2.0});

    await sync.sync(first: true);
    expect(sync.lastError, isNull);
    expect(await tx('local-only'), isNull);
    expect((await tx('from-web'))!['title'], 'Web');
    expect(await tx('coffee'), isNull, reason: 'its tombstone applies too');
  });

  test('keeping this device replaces the account and other devices', () async {
    // As if just signed in here: this device's rows, someone else's cloud.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('sync_cursor');
    await sync.load();
    expect(sync.neverSynced, isTrue);
    cloud.put('transactions', 'web-only', {'id': 'web-only', 'amount': 1.0});
    final mine = [
      for (final r in await (await txDb.database).query('transactions'))
        r['id'] as String
    ];
    expect(mine, isNotEmpty);
    expect(await sync.localEntries(), mine.length);
    expect(await sync.cloudEntries(), greaterThan(0));

    await sync.sync(first: true, keepLocal: true);
    expect(sync.lastError, isNull);
    expect(await tx('web-only'), isNull);
    expect(cloud.get('transactions', 'web-only')!['deleted'], isTrue);
    for (final id in mine) {
      expect(await tx(id), isNotNull);
      expect(cloud.get('transactions', id)!['deleted'], isFalse);
    }
    expect(await sync.cloudEntries(), mine.length);
  });

  testWidgets('both sides have data: asks, and cancel changes nothing',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final before = await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('sync_cursor');
      await sync.load();
      return sync.localEntries();
    });
    final posts = cloud.posts;
    await tester.pumpWidget(const MaterialApp(home: CloudSyncScreen()));
    await tester.tap(find.text('Sync now'));
    await settle();
    expect(find.text('Which data do you want to keep?'), findsOneWidget);
    expect(find.text("Keep this phone's data"), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle();
    expect(sync.signedIn, isFalse);
    expect(cloud.posts, posts);
    expect(await tester.runAsync(sync.localEntries), before);
    // Signed out: the steps fit a small phone.
    expect(find.textContaining('coinlybudget.com/app'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('deleting the account clears the cloud and keeps this device', () async {
    SharedPreferences.setMockInitialValues({
      'sync_access_token': _jwt(),
      'sync_refresh_token': 'r',
      'sync_expires_at': 1 << 40,
      'sync_user_id': 'user-1',
    });
    await sync.load();
    final mine = await sync.localEntries();
    expect(mine, greaterThan(0));

    cloud.failDelete = true;
    await expectLater(sync.deleteAccount(), throwsA(isA<CloudSyncException>()));
    expect(sync.signedIn, isTrue, reason: 'a failed delete must not look done');

    cloud.failDelete = false;
    await sync.deleteAccount();
    expect(cloud.rows, isEmpty);
    expect(sync.signedIn, isFalse);
    expect(await sync.localEntries(), mine);
  });

  test('web sign-in sends the raw nonce behind the token', () async {
    Map<String, dynamic>? sent;
    sync.httpClient = MockClient((req) async {
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
          jsonEncode({'access_token': _jwt(), 'refresh_token': 'r'}), 200);
    });
    await sync.signIn(idToken: 'token', nonce: 'raw');
    expect(sent, {'provider': 'google', 'id_token': 'token', 'nonce': 'raw'});
  });
}
