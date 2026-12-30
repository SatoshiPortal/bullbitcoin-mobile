import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swap_feature/swap_feature.dart';
import 'package:swaps/swaps.dart';

class _Boltz extends Mock implements BoltzSwaps {}

void main() {
  test('forwards the swap server connection attempts', () async {
    final boltz = _Boltz();
    final attempts = StreamController<SwapServerConnectionEvent>();
    when(() => boltz.serverConnection).thenAnswer((_) => attempts.stream);
    final events = SwapHomeServerCheck(boltz).connection().toList();
    final failed = SwapServerConnectionEvent(
      SwapServerConnection.connectFailed,
      DateTime.utc(2026, 12, 30),
    );
    final connected = SwapServerConnectionEvent(
      SwapServerConnection.connected,
      DateTime.utc(2026, 12, 30, 0, 0, 2),
    );
    attempts
      ..add(failed)
      ..add(connected);
    await attempts.close();
    expect(await events, [failed, connected]);
    verifyNever(boltz.checkServer);
  });
}
