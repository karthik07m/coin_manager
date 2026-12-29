import 'dart:convert';
import 'dart:io';

import 'package:coin_manager/providers/account_provider.dart';
import 'package:coin_manager/providers/category_provider.dart';
import 'package:coin_manager/providers/settings_provider.dart';
import 'package:coin_manager/providers/transaction_provider.dart';
import 'package:coin_manager/screens/setting.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _TempPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _TempPathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

class _FakePicker extends FilePicker {
  _FakePicker(this.csv);
  final String csv;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final bytes = utf8.encode(csv);
    return FilePickerResult(
        [PlatformFile(name: 'in.csv', size: bytes.length, bytes: bytes)]);
  }
}

/// Imported rows used to leave the balances on Home at their old values, and
/// new accounts and categories missing, until something else reloaded them.
void main() {
  testWidgets('import refreshes balances, accounts and categories',
      (tester) async {
    SharedPreferences.setMockInitialValues({'currencyCode': 'USD'});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final tmp = Directory.systemTemp.createTempSync('import_refresh');
    addTearDown(() => tmp.deleteSync(recursive: true));
    PathProviderPlatform.instance = _TempPathProvider(tmp.path);

    final today = DateTime.now().toIso8601String().substring(0, 10);
    FilePicker.platform = _FakePicker(
      'Date,Amount,Title,Type,Category,Account\n'
      '$today,100.00,Pay,Income,Salary,Travel Fund\n'
      '$today,25.00,Snorkel,Expense,Diving,Travel Fund\n',
    );

    final accounts = AccountProvider();
    final categories = CategoryProvider();
    await tester.runAsync(() async {
      await accounts.loadAccounts();
      await categories.fetchAllCategories();
    });
    expect(accounts.accounts.any((a) => a.name == 'Travel Fund'), isFalse);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: accounts),
        ChangeNotifierProvider.value(value: categories),
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ],
      child: const MaterialApp(home: SettingsScreen()),
    ));
    await tester.pump();

    final row = find.text('Import Transactions (Excel/CSV)');
    await tester.scrollUntilVisible(row, 300,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    for (var i = 0;
        i < 100 && find.text('Import Complete').evaluate().isEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(find.text('Import Complete'), findsOneWidget);
    final created = accounts.accounts.where((a) => a.name == 'Travel Fund');
    expect(created, hasLength(1));
    expect(created.single.currentBalance, 75.0);
    expect(categories.categories.any((c) => c.name == 'Diving'), isTrue);
  });
}
