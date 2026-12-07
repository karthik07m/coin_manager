import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../db/transaction_db_helper.dart';
import '../models/transaction.dart';
import '../providers/account_provider.dart';
import '../providers/category_provider.dart';
import '../providers/transaction_provider.dart';
import '../utilities/id_generator.dart';

/// Debug-build-only HTTP API on the phone's loopback so tool/mcp/coinly_mcp.py
/// (via `adb forward tcp:8765 tcp:8765`) can read and add transactions.
/// Never starts in release builds; bound to 127.0.0.1 so nothing on the LAN
/// can reach it.
class DevApiServer {
  static const port = 8765;
  static HttpServer? _server;
  static bool _started = false;

  static Future<void> start(BuildContext context) async {
    if (!kDebugMode || kIsWeb || _started) return;
    _started = true;
    final tx = context.read<TransactionProvider>();
    final accounts = context.read<AccountProvider>();
    final categories = context.read<CategoryProvider>();
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } catch (e) {
      debugPrint('DevApiServer: bind failed: $e');
      return;
    }
    debugPrint('DevApiServer: listening on 127.0.0.1:$port');
    _server!.listen((req) async {
      Object body;
      var status = HttpStatus.ok;
      try {
        body = await _handle(req, tx, accounts, categories);
      } catch (e) {
        status = HttpStatus.badRequest;
        body = {'error': e.toString()};
      }
      req.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await req.response.close();
    });
  }

  static Future<Object> _handle(
    HttpRequest req,
    TransactionProvider tx,
    AccountProvider accounts,
    CategoryProvider categories,
  ) async {
    if (accounts.accounts.isEmpty) await accounts.loadAccounts();
    if (categories.categories.isEmpty) await categories.fetchAllCategories();
    final path = req.uri.path;
    final q = req.uri.queryParameters;

    if (req.method == 'GET' && path == '/accounts') {
      return accounts.accounts
          .map((a) => {
                'id': a.id,
                'name': a.name,
                'type': a.type.key,
                'balance': a.currentBalance,
                'currency': a.currency,
                'is_default': a.isDefault,
              })
          .toList();
    }
    if (req.method == 'GET' && path == '/categories') {
      return categories.categories
          .map((c) => {
                'id': c.id,
                'name': c.name,
                'is_expense': c.isExpense,
                'budget': c.budget,
              })
          .toList();
    }
    if (req.method == 'GET' && path == '/transactions') {
      final rows = await TransactionDBHelper().getTransactionsByType(
        isExpense: q['is_expense'] == null ? null : q['is_expense'] == 'true',
        startDate: q['from'] == null ? null : DateTime.parse(q['from']!),
        endDate: q['to'] == null ? null : DateTime.parse(q['to']!),
      );
      final limit = int.tryParse(q['limit'] ?? '') ?? 100;
      return rows.take(limit).map((t) => _txJson(t, accounts, categories)).toList();
    }
    if (req.method == 'POST' && path == '/transactions') {
      final j = jsonDecode(await utf8.decoder.bind(req).join())
          as Map<String, dynamic>;
      final isExpense = j['is_expense'] as bool? ?? true;
      final cat = categories.categories.firstWhere(
        (c) =>
            c.isExpense == isExpense &&
            c.name.toLowerCase() == (j['category'] as String).toLowerCase(),
        orElse: () => throw ArgumentError('unknown category: ${j['category']}'),
      );
      final acc = j['account'] == null
          ? accounts.accounts.firstWhere((a) => a.isDefault,
              orElse: () => accounts.accounts.first)
          : accounts.accounts.firstWhere(
              (a) =>
                  a.name.toLowerCase() == (j['account'] as String).toLowerCase(),
              orElse: () =>
                  throw ArgumentError('unknown account: ${j['account']}'),
            );
      final t = Transaction.createNew(
        id: newId(),
        title: j['title'] as String,
        amount: (j['amount'] as num).toDouble(),
        categoryId: cat.id!,
        accountId: acc.id!,
        date: j['date'] == null
            ? DateTime.now()
            : DateTime.parse(j['date'] as String),
        isExpense: isExpense,
      );
      await tx.addTransaction(t);
      return _txJson(t, accounts, categories);
    }
    throw ArgumentError('no route ${req.method} $path');
  }

  static Map<String, Object?> _txJson(
      Transaction t, AccountProvider accounts, CategoryProvider categories) {
    String? name<T>(Iterable<T> xs, bool Function(T) test, String Function(T) f) {
      for (final x in xs) {
        if (test(x)) return f(x);
      }
      return null;
    }

    return {
      'id': t.id,
      'title': t.title,
      'amount': t.amount,
      'is_expense': t.isExpense,
      'is_transfer': t.isTransfer,
      'date': t.date.toIso8601String(),
      'category': name(categories.categories, (c) => c.id == t.categoryId,
          (c) => c.name),
      'account':
          name(accounts.accounts, (a) => a.id == t.accountId, (a) => a.name),
    };
  }
}
