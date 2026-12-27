import 'dart:math';

import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Collision-proof record id. Replaces the old
/// `DateTime.now().millisecondsSinceEpoch.toString()` pattern, which produced
/// duplicate ids when two records were created within the same millisecond
/// (rapid taps, batch generation, imports).
String newId() => _uuid.v4();

final _random = Random.secure();

/// Integer primary key for rows that sync between devices (accounts,
/// categories, debts, goals). SQLite's AUTOINCREMENT hands two devices the
/// same next id, so synced inserts pick a random one instead. Kept under
/// 2^52 so it survives a JS number on the web build.
int newIntId() =>
    (1 + _random.nextInt(0xFFFFF)) * 4294967296 + _random.nextInt(4294967295);

/// [row] with a fresh [newIntId] when it has no id yet.
Map<String, Object?> withNewIntId(Map<String, Object?> row) =>
    row['id'] == null ? {...row, 'id': newIntId()} : row;
