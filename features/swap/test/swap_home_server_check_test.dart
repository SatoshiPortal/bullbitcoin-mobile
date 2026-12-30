import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swap_feature/swap_feature.dart';
import 'package:swaps/swaps.dart';

class _Boltz extends Mock implements BoltzSwaps {}

void main() {
  test('forwards the swap server connection attempts', () async {
    final boltz = _Boltz();
    final attempts = StreamController<SwapServerConnection>();
    when(() => boltz.serverConnection).thenAnswer((_) => attempts.stream);
    final events = SwapHomeServerCheck(boltz).connection().toList();
    attempts
      ..add(SwapServerConnection.connectFailed)
      ..add(SwapServerConnection.connected);
    await attempts.close();
    expect(await events, [
      SwapServerConnection.connectFailed,
      SwapServerConnection.connected,
    ]);
    verifyNever(boltz.checkServer);
  });
}
