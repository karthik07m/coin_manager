import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

/// Folder for the app's SQLite files. Phones keep them in the documents
/// folder as before; the web has no file system, so sqflite's own (browser
/// storage) path is used there.
Future<String> dbDir() async => kIsWeb
    ? await getDatabasesPath()
    : (await getApplicationDocumentsDirectory()).path;

