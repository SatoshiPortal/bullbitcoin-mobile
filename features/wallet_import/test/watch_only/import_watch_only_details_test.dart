import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:satoshifier/satoshifier.dart' as satoshifier;
import 'package:signers/signers.dart';
import 'package:wallet_import/src/domain/watch_only/watch_only_wallet_entity.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_cubit.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_state.dart';
import 'package:wallet_import/src/watch_only/import_watch_only_view.dart';
import 'package:wallet_import/wallet_import.dart' show ImportLocalizations;

class _MockImportWatchOnlyCubit extends Mock implements ImportWatchOnlyCubit {}

class _MockWatchOnlyDescriptor extends Mock
    implements satoshifier.WatchOnlyDescriptor {}

class _MockDescriptor extends Mock implements satoshifier.Descriptor {}

Future<_MockImportWatchOnlyCubit> _pumpView(
  WidgetTester tester, {
  required satoshifier.Network network,
  BitcoinNetwork? selectedNetwork,
  bool missing = false,
  bool importing = false,
  bool signerDeviceLocked = false,
}) async {
  final descriptor = _MockDescriptor();
  when(() => descriptor.network).thenReturn(network);
  when(() => descriptor.combined).thenReturn('wpkh(test)');
  when(() => descriptor.derivation).thenReturn(satoshifier.Derivation.bip84);

  final watchOnlyDescriptor = _MockWatchOnlyDescriptor();
  when(() => watchOnlyDescriptor.descriptor).thenReturn(descriptor);

  final wallet = WatchOnlyWalletEntity.descriptor(
    watchOnlyDescriptor: watchOnlyDescriptor,
    selectedNetwork: selectedNetwork,
    signerDevice: selectedNetwork == BitcoinNetwork.regtest
        ? null
        : SignerDevice.seedsigner,
  );
  final cubit = _MockImportWatchOnlyCubit();
  when(() => cubit.state).thenReturn(
    missing
        ? const ImportWatchOnlyState()
        : ImportWatchOnlyState(watchOnlyWallet: wallet, importing: importing),
  );
  when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
  when(() => cubit.init()).thenAnswer((_) async {});
  when(() => cubit.import()).thenAnswer((_) async {});
  when(() => cubit.parsePastedInput(any())).thenAnswer((_) async {});
  when(() => cubit.close()).thenAnswer((_) async {});

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: const [
        ...ImportLocalizations.localizationsDelegates,
        BullUiLocalizations.delegate,
      ],
      supportedLocales: ImportLocalizations.supportedLocales,
      home: ImportWatchOnlyView(
        createCubit: () => cubit,
        onImported: (_) => fail('unexpected import'),
        signerDeviceLocked: signerDeviceLocked,
      ),
    ),
  );
  await tester.pumpAndSettle();

  return cubit;
}

void main() {
  testWidgets('reviews descriptor details and delegates import actions', (
    tester,
  ) async {
    final cubit = await _pumpView(
      tester,
      network: satoshifier.Network.bitcoinMainnet,
    );

    expect(find.byTooltip('Scan QR'), findsNothing);
    expect(find.text('wpkh(test)'), findsOneWidget);
    expect(find.text('Descriptor'), findsOneWidget);
    expect(find.text('VALID'), findsOneWidget);
    expect(find.text('Mainnet'), findsOneWidget);
    expect(
      find.text('${satoshifier.Derivation.bip84.label} (BIP84)'),
      findsOneWidget,
    );
    expect(find.text('Signing Device'), findsOneWidget);
    expect(find.text(SignerDevice.seedsigner.displayName), findsOneWidget);

    await tester.enterText(find.byType(EditableText).last, 'Savings');
    verify(() => cubit.updateLabel('Savings')).called(1);

    await tester.tap(find.text('Add wallet'));
    verify(() => cubit.import()).called(1);

    await tester.tap(find.byTooltip('Clear'));
    verify(() => cubit.parsePastedInput('')).called(1);

    await tester.enterText(find.byType(EditableText).first, 'zpub123');
    verify(() => cubit.parsePastedInput('zpub123')).called(1);
  });

  testWidgets('the signing device opens a picker that reports the choice', (
    tester,
  ) async {
    final cubit = await _pumpView(
      tester,
      network: satoshifier.Network.bitcoinMainnet,
    );

    await tester.ensureVisible(find.text('Signing Device'));
    await tester.tap(find.text(SignerDevice.seedsigner.displayName));
    await tester.pumpAndSettle();
    final unknown = find.text('Unknown');
    await tester.ensureVisible(unknown);
    await tester.tap(unknown);
    await tester.pumpAndSettle();

    verify(() => cubit.onSignerDeviceChanged(null)).called(1);
  });

  testWidgets('a device known from the hardware flow cannot be changed', (
    tester,
  ) async {
    final cubit = await _pumpView(
      tester,
      network: satoshifier.Network.bitcoinMainnet,
      signerDeviceLocked: true,
    );

    await tester.ensureVisible(find.text('Signing Device'));
    await tester.tap(find.text(SignerDevice.seedsigner.displayName));
    await tester.pumpAndSettle();

    expect(find.text('Unknown'), findsNothing);
    verifyNever(() => cubit.onSignerDeviceChanged(any()));
    // The key came from the device too: editing, clearing, pasting and
    // scanning are disabled.
    expect(
      tester.widget<TextField>(find.byType(TextField).first).enabled,
      isFalse,
    );
    await tester.tap(find.byTooltip('Clear'), warnIfMissed: false);
    await tester.tap(find.bySemanticsLabel('Paste'), warnIfMissed: false);
    await tester.tap(find.bySemanticsLabel('Scan'), warnIfMissed: false);
    verifyNever(() => cubit.parsePastedInput(any()));
  });

  testWidgets('Add wallet is disabled while an import runs', (tester) async {
    final cubit = await _pumpView(
      tester,
      network: satoshifier.Network.bitcoinMainnet,
      importing: true,
    );

    await tester.tap(find.text('Add wallet'));
    verifyNever(() => cubit.import());
  });

  testWidgets('regtest software descriptor has no signing-device selector', (
    tester,
  ) async {
    await _pumpView(
      tester,
      network: satoshifier.Network.bitcoinTestnet,
      selectedNetwork: BitcoinNetwork.regtest,
    );
    expect(find.text('Regtest'), findsOneWidget);
    expect(find.text('Signing Device'), findsNothing);
  });

  testWidgets('a removed descriptor during review shows the empty form', (
    tester,
  ) async {
    await _pumpView(
      tester,
      network: satoshifier.Network.bitcoinTestnet,
      missing: true,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Signing Device'), findsNothing);
    expect(find.text('VALID'), findsNothing);
  });

  testWidgets('shows the localized testnet label', (tester) async {
    await _pumpView(tester, network: satoshifier.Network.bitcoinTestnet);

    expect(find.text('Testnet'), findsOneWidget);
  });
}
