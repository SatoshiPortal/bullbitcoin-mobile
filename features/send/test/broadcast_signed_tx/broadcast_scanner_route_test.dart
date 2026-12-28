import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:electrum/electrum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:scanning/scanning.dart';
import 'package:send/setup.dart' show SendLocalizations;
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_cubit.dart';
import 'package:send/src/broadcast_signed_tx/presentation/views/broadcast_signed_tx_view.dart';
import 'package:send/src/broadcast_signed_tx/router.dart';
import 'package:spend/testing.dart';

class _MockElectrum extends Mock implements Electrum {}

class _MockTransactions extends Mock implements ElectrumTransactions {}

class _MockEnvironment extends Mock implements ActiveEnvironmentReader {}

const _tx =
    '020000000111111111111111111111111111111111111111111111111111111111111111110000000000fdffffff'
    '01a086010000000000160014222222222222222222222222222222222222222200000000';

void main() {
  Future<void> openScanner(WidgetTester tester) async {
    final camera = const MethodChannel('plugins.flutter.io/camera');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      camera,
      (call) async => call.method == 'availableCameras' ? [] : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(camera, null));

    final electrum = _MockElectrum();
    when(() => electrum.transactions).thenReturn(_MockTransactions());
    final environment = _MockEnvironment();
    when(environment.readActiveEnvironment)
        .thenAnswer((_) async => const Err(PreferencesReadFailure('test')));
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SizedBox()),
        broadcastSignedTxRoute(
          spend: FakeSpend(),
          electrum: electrum,
          environment: environment,
          goToWalletHome: (_) {},
          successImage: const AssetImage('unused.png'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: [
          bullUiLocalizationsDelegate,
          ScanningLocalizations.delegate,
          ...SendLocalizations.localizationsDelegates,
        ],
        routerConfig: router,
      ),
    );

    unawaited(
      router.pushNamed<void>(BroadcastSignedTxRoute.broadcastHome.name),
    );
    await tester.pumpAndSettle();
    unawaited(
      router.pushNamed<void>(BroadcastSignedTxRoute.broadcastScanQr.name),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a second delivery during QR exit keeps broadcast on screen', (
    tester,
  ) async {
    await openScanner(tester);
    final scanner = find.byType(QrScannerWidget, skipOffstage: false);
    tester.widget<QrScannerWidget>(scanner).onScanned(_tx);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    // The first import has popped the scanner, which is still mounted while
    // the reverse transition plays and can deliver another camera result.
    expect(find.byType(BroadcastSignedTxView), findsOneWidget);
    expect(scanner, findsOneWidget);
    expect(ModalRoute.of(tester.element(scanner))?.isCurrent, isFalse);
    tester.widget<QrScannerWidget>(scanner).onScanned(_tx);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(scanner, findsNothing);
    expect(find.byType(BroadcastSignedTxView), findsOneWidget);
  });

  testWidgets('an import completing under another route cannot pop it', (
    tester,
  ) async {
    await openScanner(tester);
    final scanner = find.byType(QrScannerWidget, skipOffstage: false);
    final context = tester.element(scanner);
    final cubit = context.read<BroadcastSignedTxCubit>();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const Text('Cover route')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cover route'), findsOneWidget);
    expect(ModalRoute.of(context)?.isCurrent, isFalse);
    expect(cubit.state.transaction, isNull);

    // The scanner is still mounted and its camera can deliver a result.
    tester.widget<QrScannerWidget>(scanner).onScanned(_tx);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(cubit.state.transaction?.data, _tx);
    expect(find.text('Cover route'), findsOneWidget);
    expect(ModalRoute.of(context)?.isCurrent, isFalse);
  });
}
