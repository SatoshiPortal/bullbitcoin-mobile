import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bull_tor/src/domain/tor_repository.dart';
import 'package:bull_tor/src/domain/usecases/set_tor_dormant_usecase.dart';
import 'package:bull_tor/tor.dart';
import 'package:bull_tor/tor_adapter.dart';

void main() {
  testWidgets('sleeps in background and wakes on resume', (tester) async {
    final repository = _FakeTorRepository();
    final controller = TorLifecycleController(
      SetTorDormantUsecase(repository),
      const TorLogger(),
    );
    addTearDown(controller.dispose);
    controller.start();
    await tester.pump();
    repository.dormancyChanges.clear();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(repository.dormancyChanges, [true]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(repository.dormancyChanges, [true, false]);
  });

  // On iOS `inactive` fires for a biometric prompt, a system alert and a
  // notification-shade pull. Sleeping on those would suspend Tor mid-request in
  // exactly the flows that prompt for biometrics.
  testWidgets('a transient inactive does not sleep', (tester) async {
    final repository = _FakeTorRepository();
    final controller = TorLifecycleController(
      SetTorDormantUsecase(repository),
      const TorLogger(),
    );
    addTearDown(controller.dispose);
    controller.start();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    repository.dormancyChanges.clear();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    expect(repository.dormancyChanges, isEmpty);
  });

  testWidgets('dormancy failure logs only the error type, not raw text', (
    tester,
  ) async {
    final warnings = <String>[];
    final repository = _FakeTorRepository(
      onSetDormant: () =>
          throw StateError('bridge 1.2.3.4:443 secret-proxy-detail'),
    );
    final controller = TorLifecycleController(
      SetTorDormantUsecase(repository),
      TorLogger(
        warningCallback: (message, {error, trace}) => warnings.add('$message'),
      ),
    );
    addTearDown(controller.dispose);
    controller.start();
    await tester.pump();
    warnings.clear();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(warnings, hasLength(1));
    expect(warnings.single, contains('StateError'));
    expect(warnings.single, isNot(contains('bridge 1.2.3.4:443')));
    expect(warnings.single, isNot(contains('secret-proxy-detail')));
  });
}

final class _FakeTorRepository implements TorRepository {
  final void Function()? onSetDormant;
  final List<bool> dormancyChanges = [];

  _FakeTorRepository({this.onSetDormant});

  @override
  TorConnectionState get current => const TorUninitialized();

  @override
  TorTransportMode get mode => TorTransportMode.automatic;

  @override
  Future<void> close() async {}

  @override
  Future<TorConnectionState> ensureReady() => throw UnimplementedError();

  @override
  Future<TorConnectionState> retry({bool snowflake = false}) =>
      throw UnimplementedError();

  @override
  Future<TorSession> openSession() => throw UnimplementedError();

  @override
  Future<TorConnectionState> setMode(TorTransportMode mode) =>
      throw UnimplementedError();

  @override
  Future<void> setDormant(bool dormant) async {
    onSetDormant?.call();
    dormancyChanges.add(dormant);
  }

  @override
  Stream<TorConnectionState> watch() => const Stream.empty();
}
