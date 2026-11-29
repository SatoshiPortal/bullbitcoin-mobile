import 'dart:async';

import 'package:flutter/services.dart';

/// Owns the copy's lifetime independently of the screen displaying it.
abstract final class Bip85Clipboard {
  static int _generation = 0;
  static Timer? _timer;
  static Future<void> _operations = Future<void>.value();

  /// Copies [value] while [mayCopy] still allows it, and reports whether the
  /// clipboard was written.
  ///
  /// The permission is read inside the serialized operation: after any earlier
  /// copy has finished and immediately before the write. The screen can lose
  /// capture blocking between the tap and its turn, so the answer observed
  /// when the copy was requested does not decide it. A refused copy writes
  /// nothing and leaves an earlier copy's pending clear alone.
  static Future<bool> copy(String value, {required bool Function() mayCopy}) =>
      _serialize(() async {
        if (!mayCopy()) return false;
        await Clipboard.setData(ClipboardData(text: value));
        final generation = ++_generation;
        _timer?.cancel();
        _timer = Timer(const Duration(seconds: 30), () {
          unawaited(
            _serialize(() async {
              try {
                final current = await Clipboard.getData(Clipboard.kTextPlain);
                if (generation == _generation && current?.text == value) {
                  await Clipboard.setData(const ClipboardData(text: ''));
                }
              } on PlatformException {
                // Clipboard access may be unavailable while the app is backgrounded.
              }
            }),
          );
        });
        return true;
      });

  static Future<T> _serialize<T>(Future<T> Function() operation) async {
    final previous = _operations;
    final completed = Completer<void>();
    _operations = completed.future;
    await previous;
    try {
      return await operation();
    } finally {
      completed.complete();
    }
  }
}
