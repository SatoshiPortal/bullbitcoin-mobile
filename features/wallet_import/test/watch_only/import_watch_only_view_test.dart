import 'package:wallet_import/src/domain/watch_only/import_watch_only_descriptor_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/import_watch_only_xpub_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/parse_watch_only_input_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/read_watch_only_network_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/watch_only_wallet_entity.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_cubit.dart';
import 'package:wallet_import/src/watch_only/import_watch_only_view.dart';
import 'package:primitives/primitives.dart' show Ok;
import 'package:preferences/preferences.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullUiLocalizations, bullUiLocalizationsDelegate;
import 'package:wallet_import/wallet_import.dart' show ImportLocalizations;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Settings extends Mock implements ActiveEnvironmentReader {}

class _Xpub extends Mock implements ImportWatchOnlyXpubUsecase {}

class _Descriptor extends Mock implements ImportWatchOnlyDescriptorUsecase {}

void main() {
  late BullUiLocalizations bullLoc;
  setUpAll(() async {
    bullLoc = await bullUiLocalizationsDelegate.load(const Locale('en'));
  });

  for (final labelCorrection in [false, true]) {
    testWidgets(
      'label edit preserves only valid errors, correction=$labelCorrection',
      (tester) async {
        // Published BIP84 test account, as entered in the FIX device campaign.
        const vpub =
            'vpub5Y6cjg78GGuNLsaPhmYsiw4gYX3HoQiRBiSwDaBXKUafCt9bNwWQiitDk5VZ5BVxYnQdwoTyXSs2JHRPAgjAvtbBrf8ZhDYe2jWAqvZVnsc';
        final parsed = await ParseWatchOnlyInputUsecase().execute(
          vpub,
          environment: Environment.testnet.networkEnv,
        );
        final wallet = ((parsed as Ok).value as WatchOnlyWalletEntity).copyWith(
          label: labelCorrection ? '' : 'NeverScanned',
        );
        final settings = _Settings();
        final importer = _Xpub();
        when(settings.readActiveEnvironment)
            .thenAnswer((_) async => Ok(Environment.testnet));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: const [
              ...ImportLocalizations.localizationsDelegates,
              bullUiLocalizationsDelegate,
            ],
            supportedLocales: ImportLocalizations.supportedLocales,
            home: ImportWatchOnlyView(
              createCubit: () => ImportWatchOnlyCubit(
                watchOnlyWallet: wallet,
                importWatchOnlyXpubUsecase: importer,
                importWatchOnlyDescriptorUsecase: _Descriptor(),
                parseWatchOnlyInputUsecase: ParseWatchOnlyInputUsecase(),
                readNetworkUsecase: ReadWatchOnlyNetworkUsecase(settings),
              ),
              onImported: (_) => fail('unexpected import'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // The form was captured on testnet; switch the live selection before
        // submission to keep testing a real mismatch after regtest support.
        if (!labelCorrection) {
          when(settings.readActiveEnvironment)
              .thenAnswer((_) async => Ok(Environment.mainnet));
        }
        for (var attempt = 0; attempt < 2; attempt++) {
          final button = find.text(
            bullLoc.importWatchOnlyAddWallet.toUpperCase(),
          );
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byType(TextField).last,
            labelCorrection ? 'Corrected label' : 'Renamed wallet',
          );
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 8));
          await tester.pumpAndSettle();
          expect(
            find.text(
              labelCorrection
                  ? bullLoc.importWatchOnlyErrorLabelRequired
                  : bullLoc.importWatchOnlyErrorNetworkMismatch,
            ),
            labelCorrection ? findsNothing : findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          if (labelCorrection) break;
        }
        verifyZeroInteractions(importer);
      },
    );
  }

  testWidgets('paste reads the clipboard and typing/clearing edits the key', (
    tester,
  ) async {
    const vpub =
        'vpub5Y6cjg78GGuNLsaPhmYsiw4gYX3HoQiRBiSwDaBXKUafCt9bNwWQiitDk5VZ5BVxYnQdwoTyXSs2JHRPAgjAvtbBrf8ZhDYe2jWAqvZVnsc';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': vpub};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final settings = _Settings();
    when(settings.readActiveEnvironment)
        .thenAnswer((_) async => Ok(Environment.testnet));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          ...ImportLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ImportLocalizations.supportedLocales,
        home: ImportWatchOnlyView(
          createCubit: () => ImportWatchOnlyCubit(
            importWatchOnlyXpubUsecase: _Xpub(),
            importWatchOnlyDescriptorUsecase: _Descriptor(),
            parseWatchOnlyInputUsecase: ParseWatchOnlyInputUsecase(),
            readNetworkUsecase: ReadWatchOnlyNetworkUsecase(settings),
          ),
          onImported: (_) => fail('unexpected import'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Scan QR'), findsNothing);
    await tester.showKeyboard(find.byType(EditableText).first);
    await tester
        .state<EditableTextState>(find.byType(EditableText).first)
        .pasteText(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    expect(find.text(vpub), findsOneWidget);
    expect(find.text('VALID'), findsOneWidget);

    await tester.enterText(find.byType(EditableText).first, '');
    await tester.pumpAndSettle();
    expect(find.text('VALID'), findsNothing);

    await tester.enterText(find.byType(TextField).first, vpub);
    await tester.pumpAndSettle();
    expect(find.text('VALID'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
