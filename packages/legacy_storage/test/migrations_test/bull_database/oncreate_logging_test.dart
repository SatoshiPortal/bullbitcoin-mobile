import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  test('a refused first launch logs the error type, not its text', () async {
    final directory = await Directory.systemTemp.createTemp('oncreate-log-');
    addTearDown(() async {
      await log.flush();
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory);
    final file = File('${directory.path}/${SqliteDatabase.name}.sqlite');
    // A table the first launch does not seed, holding a row at user_version 0:
    // onCreate refuses with a StateError that names the table.
    sqlite3.open(file.path)
      ..execute('CREATE TABLE sentinel_user_data (value TEXT)')
      ..execute("INSERT INTO sentinel_user_data VALUES ('x')")
      ..close();

    final database = SqliteDatabase(NativeDatabase(file));
    await expectLater(
      database.customSelect('SELECT 1').get(),
      throwsStateError,
    );
    await database.close();

    final lines = await log.readLogs();
    final failure = lines.where(
      (line) => line.contains('drift onCreate failed'),
    );
    expect(failure, hasLength(1));
    expect(failure.single.split('\t')[3], 'StateError');
    for (final line in lines) {
      expect(line, isNot(contains('sentinel_user_data')));
    }
  });
}
