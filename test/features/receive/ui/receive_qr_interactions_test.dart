import 'package:receive_pages/receive_pages.dart'
    show ReceiveAddressSheet, ReceiveLocalizations;
import 'package:primitives/primitives.dart' show BitcoinNetwork, ScriptType;

import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:address_view/address_view.dart';
import 'package:receive/testing.dart';
import 'package:receive/receive.dart' show ReceiveWallet;
import 'package:bb_mobile/localizations.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Receive extends Mock implements ReceiveBloc {
  // The open "More options" offers earlier notes as suggestions.
  @override
  Future<Set<String>> fetchDistinctLabels() async => {};
}

ReceiveState _state() {
  final wallet = ReceiveWallet(
    id: 'savings',
    label: 'Savings',
    network: BitcoinNetwork.mainnet,
    scriptType: ScriptType.bip84,
    signsLocally: true,
    signerDevice: null,
    balanceSat: BigInt.zero,
  );
  final now = DateTime.utc(2026);
  return ReceiveState(
    type: ReceiveType.bitcoin,
    wallet: wallet,
    walletAdmitted: true,
    inputAmountCurrencyCode: 'sats',
    inputAmount: '25000',
    payjoinAttemptSettled: true,
    confirmedAmountSat: 25000,
    note: 'Coffee',
    bitcoinAddress: WalletAddress(
      walletId: wallet.id,
      index: 0,
      address: 'bc1qpublic',
      createdAt: now,
      updatedAt: now,
    ),
  );
}

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  localizationsDelegates: const [
    ReceiveLocalizations.delegate,
    bullUiLocalizationsDelegate,
    ...appLocalizationsDelegates,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  test(
    'on-chain QR checks draft validity, address owner and Payjoin readiness',
    () {
      final current = _state();
      final preparingPayjoin = current.copyWith(payjoinAttemptSettled: false);
      expect(preparingPayjoin.canShowQr, isTrue);
      expect(preparingPayjoin.displayQrData, isEmpty);
      expect(current.displayQrData, current.qrData);
      for (final state in [
        current.copyWith(amountEntryValid: false),
        current.copyWith(walletAdmitted: false),
        current.copyWith(
          bitcoinAddress: current.bitcoinAddress!.copyWith(walletId: 'old'),
        ),
      ]) {
        expect(state.canShowQr, isFalse);
        expect(state.displayQrData, isEmpty);
      }
    },
  );

  testWidgets('closing the amount sheet confirms what was typed', (
    tester,
  ) async {
    final bloc = _Receive();
    final states = StreamController<ReceiveState>.broadcast();
    addTearDown(states.close);
    var state = _state().copyWith(
      walletAdmitted: true,
      inputAmountCurrencyCode: 'sats',
      inputAmount: '321',
      confirmedAmountSat: 321,
    );
    when(() => bloc.state).thenAnswer((_) => state);
    when(() => bloc.stream).thenAnswer((_) => states.stream);
    when(() => bloc.isClosed).thenReturn(false);
    when(() => bloc.add(const ReceiveAmountConfirmed())).thenAnswer((_) {
      state = state.copyWith(confirmedAmountSat: 654);
      states.add(state);
    });
    await tester.pumpWidget(
      _app(
        BlocProvider<ReceiveBloc>.value(
          value: bloc,
          child: const Scaffold(body: ReceiveQrContainer()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A set amount opens More options with its row: the amount and Edit.
    // The full-width QR can push the row below the fold.
    await tester.ensureVisible(find.bySemanticsLabel(RegExp(r'^Edit\b')));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Edit\b')));
    await tester.pumpAndSettle();
    expect(find.text('Request an amount'), findsOneWidget);

    // Typed, then Done before the field's own pause confirms it.
    state = state.copyWith(inputAmount: '654');
    states.add(state);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Done'));
    await tester.pumpAndSettle();
    verify(() => bloc.add(const ReceiveAmountConfirmed())).called(1);
    expect(find.text('Request an amount'), findsNothing);
  });

  testWidgets(
    'the address opens its sheet, whose Copy address takes the request',
    (tester) async {
      final state = _state();
      final bloc = _Receive();
      when(() => bloc.state).thenReturn(state);
      when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        _app(
          BlocProvider<ReceiveBloc>.value(
            value: bloc,
            child: const Scaffold(body: ReceiveQrContainer()),
          ),
        ),
      );
      const request = 'bitcoin:bc1qpublic?amount=0.00025&message=Coffee';
      // No copy buttons on the page: the address opens its sheet, which
      // shows the whole request.
      expect(find.bySemanticsLabel('Copy link'), findsNothing);
      await tester.ensureVisible(find.bySemanticsLabel(RegExp('^Address: ')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^Address: ')));
      await tester.pumpAndSettle();
      final sheet = find.byType(ReceiveAddressSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.byType(SelectableText)),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SelectableText>(
              find.descendant(of: sheet, matching: find.byType(SelectableText)),
            )
            .data,
        request,
      );
      // Copy takes the request, so the amount is locked, and closes.
      await tester.tap(find.text('COPY ADDRESS'));
      await tester.pumpAndSettle();
      expect(copied, request);
      expect(sheet, findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    },
  );
}
