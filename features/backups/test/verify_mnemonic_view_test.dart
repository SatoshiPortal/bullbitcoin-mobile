import 'dart:async';

import 'package:backups/backups.dart';
import 'package:backups/src/backups_l10n.dart';
import 'package:backups/src/domain/backup_wallet.dart';
import 'package:backups/src/domain/test_wallet_backup_failure.dart';
import 'package:backups/src/presentation/bloc/test_wallet_backup_bloc.dart';
import 'package:backups/src/views/verify_mnemonic_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBrandAssets,
        BullMnemonicWordsShimmer,
        BullText,
        BullThemeX,
        BullTypographyX,
        bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show Secret;

class _FakeTestWalletBackupBloc extends Fake implements TestWalletBackupBloc {
  _FakeTestWalletBackupBloc(this.state);

  @override
  final TestWalletBackupState state;

  @override
  Stream<TestWalletBackupState> get stream => const Stream.empty();

  @override
  Future<Result<Secret, TestWalletBackupFailure>> loadSelectedWalletSecret() =>
      Completer<Result<Secret, TestWalletBackupFailure>>().future;
}

void main() {
  Future<void> pumpView(WidgetTester tester, TestWalletBackupBloc bloc) =>
      tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: const [
            BackupsFeature.localizationsDelegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: const [Locale('en')],
          home: BlocProvider<TestWalletBackupBloc>.value(
            value: bloc,
            child: VerifyMnemonicView(
              onTestSucceeded: (_) {},
              successImage: BullBrandAssets.success,
            ),
          ),
        ),
      );

  void expectFieldManualLoadingLayout(WidgetTester tester) {
    final viewContext = tester.element(find.byType(VerifyMnemonicView));
    final loc = viewContext.loc;

    final headingFinder = find.byWidgetPredicate(
      (widget) =>
          widget is BullText && widget.text == loc.testBackupTapWordsInOrder,
    );
    final promptFinder = find.byWidgetPredicate(
      (widget) =>
          widget is BullText &&
          widget.text == loc.testBackupWhatIsWordNumber(1),
    );
    expect(headingFinder, findsOneWidget);
    expect(promptFinder, findsOneWidget);

    final heading = tester.widget<BullText>(headingFinder);
    final prompt = tester.widget<BullText>(promptFinder);
    expect(
      heading.style,
      viewContext.bullType.subtitle.copyWith(
        fontWeight: FontWeight.w600,
        color: viewContext.bull.text,
      ),
    );
    expect(
      prompt.style,
      viewContext.bullType.caption.copyWith(
        fontWeight: FontWeight.w700,
        color: viewContext.bull.textMuted,
        letterSpacing: 0,
      ),
    );

    final shimmer = tester.widget<BullMnemonicWordsShimmer>(
      find.byType(BullMnemonicWordsShimmer),
    );
    expect(shimmer.itemHeight, 40);
    expect(shimmer.bottomSpacing, 8);
  }

  testWidgets(
    'uses Field Manual instructions layout and aligned shimmer before wallet selection',
    (tester) async {
      final bloc = _FakeTestWalletBackupBloc(const TestWalletBackupState());
      await pumpView(tester, bloc);
      await tester.pump();

      expectFieldManualLoadingLayout(tester);
    },
  );

  testWidgets(
    'the wallet picker has a localized name and an accessible tap target',
    (tester) async {
      const primary = BackupWallet(
        id: 'wallet-1',
        label: 'Main',
        network: BitcoinNetwork.mainnet,
        isDefault: true,
        fingerprint: null,
      );
      const secondary = BackupWallet(
        id: 'wallet-2',
        label: 'Secondary',
        network: BitcoinNetwork.mainnet,
        isDefault: false,
        fingerprint: null,
      );
      final bloc = _FakeTestWalletBackupBloc(
        const TestWalletBackupState(
          wallets: [primary, secondary],
          selectedWallet: primary,
        ),
      );
      await pumpView(tester, bloc);
      final loc = tester.element(find.byType(VerifyMnemonicView)).loc;
      final picker = find.byTooltip(loc.testBackupSelectWallet);
      expect(picker, findsOneWidget);
      expect(tester.getSize(picker).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(picker).height, greaterThanOrEqualTo(48));
    },
  );

  testWidgets(
    'uses Field Manual instructions layout and aligned shimmer while selected secret loads',
    (tester) async {
      final wallet = BackupWallet(
        id: 'wallet-1',
        label: 'Main',
        network: BitcoinNetwork.mainnet,
        isDefault: true,
        fingerprint: Fingerprint('deadbeef'),
      );
      final bloc = _FakeTestWalletBackupBloc(
        TestWalletBackupState(wallets: [wallet], selectedWallet: wallet),
      );
      await pumpView(tester, bloc);
      await tester.pump();

      expectFieldManualLoadingLayout(tester);
    },
  );
}
