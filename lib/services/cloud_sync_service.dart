import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../db/category_db_helper.dart';
import '../db/debt_db_helper.dart';
import '../db/goal_db_helper.dart';
import '../db/monthly_budget_db_helper.dart';
import '../db/transaction_db_helper.dart';
import '../providers/settings_provider.dart';
import 'ai_assistant_service.dart';
import 'google_drive_backup_service.dart';

class _Table {
  const _Table(this.name, this.open, this.key);
  final String name;
  final Future<Database> Function() open;

  /// Columns that identify a row on every device. Tables keyed by a natural
  /// key (budgets) leave their local autoincrement id out of the synced data.
  final List<String> key;
}

class CloudSyncException implements Exception {
  CloudSyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Keeps this device's data in step with the user's other devices through
/// one Supabase table (`sync_rows`, one row per local row).
///
/// Each sync pulls rows other devices changed since the last pull, then
/// pushes local rows that differ from what was last synced. Local rows are
/// compared with a stored copy of their last synced form, so no table needs
/// change tracking of its own.
///
/// ponytail: per-row last-write-wins, and a pull overwrites a local edit of
/// the same row that wasn't pushed yet. Fine for one person on two devices;
/// field-level merge if that ever bites.
class CloudSyncService extends ChangeNotifier {
  CloudSyncService._();
  static final CloudSyncService instance = CloudSyncService._();

  /// OAuth "Web application" client id from Google Cloud. Android needs it
  /// to get an ID token Supabase accepts. Not a secret; the client secret
  /// lives only in Supabase.
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue:
        '861917279081-3b8kj86plb109r853g8j1r7li8iub99o.apps.googleusercontent.com',
  );

  static final String _base = () {
    final u = Uri.parse(SettingsProvider.defaultAiFunctionUrl);
    return '${u.scheme}://${u.authority}';
  }();

  static final _tables = [
    _Table('transactions', () => TransactionDBHelper().database, ['id']),
    _Table('accounts', () => TransactionDBHelper().database, ['id']),
    _Table('recurring_skips', () => TransactionDBHelper().database,
        ['recurrence_id', 'year', 'month']),
    _Table('categories', () => DBHelper().database, ['id']),
    _Table('budget_values', () => MonthlyBudgetDBHelper().database,
        ['category_name', 'month_key']),
    _Table(
        'budget_totals', () => MonthlyBudgetDBHelper().database, ['month_key']),
    _Table('debts', () => DebtDBHelper().database, ['id']),
    _Table('debt_payments', () => DebtDBHelper().database, ['id']),
    _Table('goals', () => GoalDBHelper().database, ['id']),
    _Table('goal_contributions', () => GoalDBHelper().database, ['id']),
  ];

  /// Preferences that describe the user's money rather than this device,
  /// with their type: on the web every number is a double at runtime.
  static const _syncedPrefs = {
    'currencyCode': 'string',
    'currencySymbol': 'string',
    'regionalPreferences': 'string',
    'budgetRule': 'string',
    'monthlyIncome': 'double',
    'monthlyBudget': 'double',
    'defaultIncome': 'double',
    'recurIncome': 'bool',
    'recurBudget': 'bool',
    'incomeDay': 'int',
    'lastAutoIncomeMonth': 'string',
  };
  static const _prefsTable = '_prefs';

  static const _kAccess = 'sync_access_token';
  static const _kRefresh = 'sync_refresh_token';
  static const _kExpiry = 'sync_expires_at';
  static const _kUserId = 'sync_user_id';
  static const _kEmail = 'sync_email';
  static const _kCursor = 'sync_cursor';
  static const _kLastSynced = 'sync_last_synced';

  @visibleForTesting
  http.Client httpClient = http.Client();
  http.Client get _http => httpClient;
  Database? _state;
  Future<void>? _running;

  String? email;
  String? _userId;
  DateTime? lastSynced;
  String? lastError;
  bool get signedIn => _userId != null;
  bool get syncing => _running != null;

  /// True until this device's first sync, which may replace local data and
  /// so only runs when asked for (see [sync]), never from the timer.
  bool neverSynced = true;
  bool _firstSyncAllowed = false;

  /// Called after a pull changed local data, so screens can reload.
  VoidCallback? onRemoteChange;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _userId = prefs.getString(_kUserId);
    email = prefs.getString(_kEmail);
    final last = prefs.getString(_kLastSynced);
    lastSynced = last == null ? null : DateTime.tryParse(last);
    neverSynced = prefs.getString(_kCursor) == null;
    notifyListeners();
  }

  // ---------------------------------------------------------------- auth

  // Phones only. A new client each time, as Drive backup may have replaced
  // the plugin's setup since (see GoogleDriveBackupService.resetClient).
  GoogleSignIn get _google => GoogleSignIn(
        scopes: const ['email'],
        clientId: GoogleDriveBackupService.appClientId,
        serverClientId: googleWebClientId,
      );

  /// Signs in to Supabase with [idToken] and the raw [nonce] behind it, both
  /// from Google's button on the web, or with an account picked now (phones).
  Future<void> signIn({String? idToken, String? nonce}) async {
    try {
      if (idToken == null) {
        final account = await _google.signIn();
        if (account == null) throw CloudSyncException('Sign-in cancelled.');
        idToken = (await account.authentication).idToken;
      }
      if (idToken == null) {
        throw CloudSyncException('Google returned no ID token.');
      }
      final res = await _http.post(
        Uri.parse('$_base/auth/v1/token?grant_type=id_token'),
        headers: _anonHeaders,
        body: jsonEncode({
          'provider': 'google',
          'id_token': idToken,
          if (nonce != null) 'nonce': nonce,
        }),
      );
      if (res.statusCode != 200) {
        throw CloudSyncException(
            'Sign-in failed (${res.statusCode}): ${res.body}');
      }
      await _saveSession(jsonDecode(res.body) as Map<String, dynamic>);
    } finally {
      if (!kIsWeb) GoogleDriveBackupService().resetClient();
    }
  }

  /// Stops syncing on this device. Local data stays.
  Future<void> signOut() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in [
      _kAccess,
      _kRefresh,
      _kExpiry,
      _kUserId,
      _kEmail,
      _kCursor,
      _kLastSynced
    ]) {
      await prefs.remove(k);
    }
    await (await _stateDb()).delete('base');
    _userId = null;
    email = null;
    lastSynced = null;
    lastError = null;
    neverSynced = true;
    _firstSyncAllowed = false;
    if (!kIsWeb) {
      await _google.signOut().catchError((_) => null);
      GoogleDriveBackupService().resetClient();
    }
    notifyListeners();
  }

  /// Deletes the account and its cloud copy for good, then signs out. The
  /// data on this device stays.
  Future<void> deleteAccount() async {
    final res = await _http.post(
        Uri.parse('$_base/rest/v1/rpc/delete_my_account'),
        headers: await _headers(),
        body: '{}');
    _check(res);
    await signOut();
  }

  Map<String, String> get _anonHeaders => {
        'Content-Type': 'application/json',
        'apikey': AiAssistantService.anonKey,
      };

  Future<void> _saveSession(Map<String, dynamic> s) async {
    final prefs = await SharedPreferences.getInstance();
    final access = s['access_token'] as String;
    await prefs.setString(_kAccess, access);
    await prefs.setString(_kRefresh, s['refresh_token'] as String);
    await prefs.setInt(
        _kExpiry,
        (s['expires_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch ~/ 1000 +
                ((s['expires_in'] as num?)?.toInt() ?? 3600));
    // The JWT carries the user id and email; no extra round trip needed.
    final claims = jsonDecode(utf8.decode(
            base64Url.decode(base64Url.normalize(access.split('.')[1]))))
        as Map<String, dynamic>;
    _userId = claims['sub'] as String;
    email = claims['email'] as String?;
    await prefs.setString(_kUserId, _userId!);
    if (email != null) await prefs.setString(_kEmail, email!);
    notifyListeners();
  }

  Future<Map<String, String>> _headers() async {
    final prefs = await SharedPreferences.getInstance();
    var access = prefs.getString(_kAccess);
    final expiry = prefs.getInt(_kExpiry) ?? 0;
    if (access == null ||
        DateTime.now().millisecondsSinceEpoch ~/ 1000 > expiry - 60) {
      final res = await _http.post(
        Uri.parse('$_base/auth/v1/token?grant_type=refresh_token'),
        headers: _anonHeaders,
        body: jsonEncode({'refresh_token': prefs.getString(_kRefresh)}),
      );
      if (res.statusCode == 400 || res.statusCode == 401) {
        await signOut();
        throw CloudSyncException('Signed out of cloud sync. Sign in again.');
      }
      if (res.statusCode != 200) {
        throw CloudSyncException(
            'Could not reach the cloud (${res.statusCode}).');
      }
      await _saveSession(jsonDecode(res.body) as Map<String, dynamic>);
      access = prefs.getString(_kAccess);
    }
    return {..._anonHeaders, 'Authorization': 'Bearer $access'};
  }

  // ---------------------------------------------------------------- sync

  /// Whether the account already holds data from another device.
  Future<bool> cloudHasData() async {
    final res = await _http.get(
        Uri.parse('$_base/rest/v1/sync_rows?select=k&limit=1'),
        headers: await _headers());
    _check(res);
    return (jsonDecode(res.body) as List).isNotEmpty;
  }

  /// What the user entered themselves. Accounts and categories don't count:
  /// every install starts with some.
  static const _entryTables = ['transactions', 'debts', 'goals'];

  Future<int> localEntries() async {
    var n = 0;
    for (final t in _tables.where((t) => _entryTables.contains(t.name))) {
      n += Sqflite.firstIntValue(await (await t.open())
          .rawQuery('SELECT COUNT(*) FROM ${t.name}'))!;
    }
    return n;
  }

  Future<int> cloudEntries() async {
    final res = await _http.get(
        Uri.parse('$_base/rest/v1/sync_rows?select=k&deleted=is.false'
            '&tbl=in.(${_entryTables.join(',')})&limit=1'),
        headers: {...await _headers(), 'Prefer': 'count=exact'});
    _check(res);
    // "0-0/812", or "*/0" when there are none.
    return int.parse(res.headers['content-range']!.split('/').last);
  }

  /// One pull + push. Concurrent calls share the run in flight. Pass
  /// [first] once the user agreed to a first sync: it replaces this device's
  /// data with the account's, or with [keepLocal] the other way round.
  Future<void> sync({bool first = false, bool keepLocal = false}) {
    if (first) _firstSyncAllowed = true;
    if (!signedIn || (neverSynced && !_firstSyncAllowed)) return Future.value();
    return _running ??= _sync(keepLocal).whenComplete(() {
      _running = null;
      notifyListeners();
    });
  }

  Future<void> _sync(bool keepLocal) async {
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_kCursor) == null && await cloudHasData()) {
        // First sync of this device onto an account another device filled:
        // adopt the cloud copy. Merging would clash the small autoincrement
        // ids older installs gave accounts and categories.
        await (keepLocal ? _adoptLocal(prefs) : _clearLocal());
      }
      final changed = await _pull(prefs);
      await _push();
      lastSynced = DateTime.now();
      neverSynced = false;
      lastError = null;
      await prefs.setString(_kLastSynced, lastSynced!.toIso8601String());
      if (changed) onRemoteChange?.call();
    } catch (e) {
      lastError = e.toString();
      debugPrint('Cloud sync failed: $e');
    }
  }

  /// Up to 1000 rows changed after [cursor], oldest first.
  Future<List<Map<String, dynamic>>> _fetch(String? cursor) async {
    final res = await _http.get(
      Uri.parse('$_base/rest/v1/sync_rows').replace(queryParameters: {
        'select': 'tbl,k,data,deleted,synced_at',
        'order': 'synced_at.asc',
        'limit': '1000',
        if (cursor != null) 'synced_at': 'gt.$cursor',
      }),
      headers: await _headers(),
    );
    _check(res);
    return (jsonDecode(res.body) as List).cast<Map<String, dynamic>>();
  }

  /// Makes this device's data the account's data. Every cloud row is noted
  /// as last synced without being applied, so the push that follows uploads
  /// this device's rows and deletes the others. Nothing is saved until the
  /// whole account was read: a half-read one must not look like a sync.
  Future<void> _adoptLocal(SharedPreferences prefs) async {
    final batch = (await _stateDb()).batch()..delete('base');
    String? cursor;
    while (true) {
      final rows = await _fetch(cursor);
      for (final r in rows) {
        if (r['deleted'] == true || r['data'] == null) continue;
        batch.insert('base',
            {'tbl': r['tbl'], 'k': r['k'], 'data': jsonEncode(r['data'])},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (rows.isNotEmpty) cursor = rows.last['synced_at'] as String;
      if (rows.length < 1000) break;
    }
    await batch.commit(noResult: true);
    await prefs.setString(_kCursor, cursor!); // only runs when it has data
  }

  Future<bool> _pull(SharedPreferences prefs) async {
    var changed = false;
    while (true) {
      final cursor = prefs.getString(_kCursor);
      final rows = await _fetch(cursor);
      for (final r in rows) {
        if (await _apply(r['tbl'] as String, r['k'] as String,
            r['data'] as Map<String, dynamic>?, r['deleted'] == true)) {
          changed = true;
        }
      }
      // ponytail: a cursor on commit time can miss a row whose transaction
      // committed late with an earlier timestamp; a per-user sequence if
      // two devices ever write at the very same moment.
      if (rows.isNotEmpty) {
        await prefs.setString(_kCursor, rows.last['synced_at'] as String);
      } else if (cursor == null) {
        await prefs.setString(_kCursor, '1970-01-01T00:00:00Z');
      }
      if (rows.length < 1000) return changed;
    }
  }

  /// Writes one remote row locally. Returns whether local data changed.
  Future<bool> _apply(
      String tbl, String k, Map<String, dynamic>? data, bool deleted) async {
    final state = await _stateDb();
    final before = await _baseline(state, tbl, k);
    // This device's own upload coming back, or a row it already has. Skip
    // it: applying it would undo a local edit or delete made since.
    if (!deleted &&
        data != null &&
        before != null &&
        _canon(data) == _canon(jsonDecode(before) as Map<String, dynamic>)) {
      return false;
    }
    String? after;

    if (tbl == _prefsTable) {
      final prefs = await SharedPreferences.getInstance();
      if (!_syncedPrefs.containsKey(k)) return false;
      if (deleted || data == null) {
        await prefs.remove(k);
      } else {
        final v = data['v'];
        switch (_syncedPrefs[k]) {
          case 'bool':
            await prefs.setBool(k, v as bool);
          case 'int':
            await prefs.setInt(k, (v as num).toInt());
          case 'double':
            await prefs.setDouble(k, (v as num).toDouble());
          default:
            await prefs.setString(k, v.toString());
        }
        after = _prefJson(prefs, k);
      }
    } else {
      final t = _tables.where((t) => t.name == tbl).firstOrNull;
      if (t == null || data == null) return false; // a table this build lacks
      final db = await t.open();
      final where = t.key.map((c) => '$c = ?').join(' AND ');
      final args = t.key.map((c) => data[c]).toList();
      if (deleted) {
        await db.delete(t.name, where: where, whereArgs: args);
      } else {
        final row = await _fit(db, t.name, data);
        // Update in place rather than delete + insert, which would fire
        // ON DELETE CASCADE on a parent row if foreign keys are ever on.
        final n = await db.update(t.name, row, where: where, whereArgs: args);
        if (n == 0) await db.insert(t.name, row);
        final local = await db.query(t.name, where: where, whereArgs: args);
        after = jsonEncode(_rowData(t, local.first));
      }
    }

    // The baseline is always this device's own reading of the row, so the
    // push that follows sees no difference and nothing echoes back.
    if (after == null) {
      await state
          .delete('base', where: 'tbl = ? AND k = ?', whereArgs: [tbl, k]);
    } else {
      await state.insert('base', {'tbl': tbl, 'k': k, 'data': after},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    return before != after;
  }

  Future<void> _push() async {
    final state = await _stateDb();
    final upserts = <Map<String, dynamic>>[];
    final baselines = <List<String?>>[]; // [tbl, k, newJsonOrNullIfDeleted]

    Future<void> diff(
        String tbl,
        Map<String, String> current,
        Map<String, dynamic> Function(String k, String json) payload,
        Map<String, dynamic> Function(String k) deletedPayload) async {
      final base = {
        for (final r
            in await state.query('base', where: 'tbl = ?', whereArgs: [tbl]))
          r['k'] as String: r['data'] as String
      };
      current.forEach((k, json) {
        if (base[k] != json) {
          upserts.add(
              {'tbl': tbl, 'k': k, 'data': payload(k, json), 'deleted': false});
          baselines.add([tbl, k, json]);
        }
      });
      for (final k in base.keys) {
        if (!current.containsKey(k)) {
          upserts.add(
              {'tbl': tbl, 'k': k, 'data': deletedPayload(k), 'deleted': true});
          baselines.add([tbl, k, null]);
        }
      }
    }

    for (final t in _tables) {
      final db = await t.open();
      final rows = {
        for (final r in await db.query(t.name))
          _key(t, r): jsonEncode(_rowData(t, r))
      };
      final keyCols = {
        for (final r
            in await state.query('base', where: 'tbl = ?', whereArgs: [t.name]))
          r['k'] as String:
              jsonDecode(r['data'] as String) as Map<String, dynamic>
      };
      await diff(
          t.name,
          rows,
          (k, json) => jsonDecode(json),
          // A tombstone carries the key columns so other devices know which
          // row to delete.
          (k) => {for (final c in t.key) c: keyCols[k]?[c]});
    }

    final prefs = await SharedPreferences.getInstance();
    await diff(
      _prefsTable,
      {
        for (final k in _syncedPrefs.keys)
          if (prefs.containsKey(k)) k: _prefJson(prefs, k)!
      },
      (k, json) => jsonDecode(json),
      (k) => {},
    );

    if (upserts.isEmpty) return;
    for (var i = 0; i < upserts.length; i += 500) {
      final chunk = upserts.sublist(i, (i + 500).clamp(0, upserts.length));
      final res = await _http.post(
        Uri.parse('$_base/rest/v1/sync_rows?on_conflict=user_id,tbl,k'),
        headers: {
          ...await _headers(),
          'Prefer': 'resolution=merge-duplicates,return=minimal',
        },
        body: jsonEncode([
          for (final u in chunk) {...u, 'user_id': _userId}
        ]),
      );
      _check(res);
    }
    final batch = state.batch();
    for (final b in baselines) {
      if (b[2] == null) {
        batch.delete('base',
            where: 'tbl = ? AND k = ?', whereArgs: [b[0], b[1]]);
      } else {
        batch.insert('base', {'tbl': b[0], 'k': b[1], 'data': b[2]},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<void> _clearLocal() async {
    for (final t in _tables) {
      await (await t.open()).delete(t.name);
    }
    await (await _stateDb()).delete('base');
    // The cloud copy comes with its own settings; skip onboarding.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isFirstLaunch', false);
  }

  // ---------------------------------------------------------------- helpers

  static String _key(_Table t, Map<String, Object?> row) =>
      t.key.map((c) => '${row[c]}').join('|');

  static Map<String, Object?> _rowData(_Table t, Map<String, Object?> row) =>
      t.key.contains('id') ? row : (Map.of(row)..remove('id'));

  /// Comparable form of a row: sorted keys (Postgres reorders them) and
  /// numbers as doubles (the web can't tell 6 from 6.0).
  static String _canon(Map<String, dynamic> row) =>
      jsonEncode(SplayTreeMap<String, Object?>.from(
          row.map((k, v) => MapEntry(k, v is num ? v.toDouble() : v))));

  static String? _prefJson(SharedPreferences prefs, String k) {
    final v = prefs.get(k);
    return v == null ? null : jsonEncode({'v': v});
  }

  /// [data] trimmed to the columns this device's table actually has. Old
  /// installs name the opening balance `balance`, newer ones `initial_balance`.
  final Map<String, Set<String>> _columns = {};
  Future<Map<String, Object?>> _fit(
      Database db, String table, Map<String, dynamic> data) async {
    final cols = _columns[table] ??= {
      for (final c in await db.rawQuery('PRAGMA table_info($table)'))
        c['name'] as String
    };
    final row = Map<String, Object?>.of(data);
    if (!cols.contains('balance') && row.containsKey('balance')) {
      row['initial_balance'] ??= row.remove('balance');
    }
    if (!cols.contains('initial_balance') &&
        row.containsKey('initial_balance')) {
      row['balance'] ??= row.remove('initial_balance');
    }
    row.removeWhere((k, _) => !cols.contains(k));
    return row;
  }

  Future<String?> _baseline(Database state, String tbl, String k) async {
    final r = await state.query('base',
        columns: ['data'], where: 'tbl = ? AND k = ?', whereArgs: [tbl, k]);
    return r.isEmpty ? null : r.first['data'] as String;
  }

  Future<Database> _stateDb() async => _state ??= await openDatabase(
        p.join(await getDatabasesPath(), 'sync_state.db'),
        version: 1,
        onCreate: (db, _) => db.execute(
            'CREATE TABLE base(tbl TEXT, k TEXT, data TEXT, PRIMARY KEY (tbl, k))'),
      );

  void _check(http.Response res) {
    if (res.statusCode >= 300) {
      throw CloudSyncException('Cloud error ${res.statusCode}: ${res.body}');
    }
  }
}
