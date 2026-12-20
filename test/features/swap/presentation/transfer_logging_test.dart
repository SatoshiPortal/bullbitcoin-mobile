import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // The logger persists only the error type for severe and shout and hands the
  // original error to the reporter, whose beforeSend strips exception text
  // (packages/bull_logger and packages/bull_reporting tests). What a call site
  // must never do is interpolate the raw error into the message.
  test('transfer error reports never interpolate raw errors', () {
    final source = File('features/swap/lib/src/presentation/transfer_bloc.dart')
        .readAsStringSync();

    expect(source, isNot(contains(r'failed: $error')));
    expect(source, isNot(contains('error: e.toString()')));
    expect(source, isNot(contains(r"'$e'")));
  });
}
