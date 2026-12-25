import 'dart:ui' show Tristate;

import 'package:bull_ui/bull_ui.dart'
    show BullUiLocalizations, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fees_feature.dart';
import 'package:fees_pages/fees_pages.dart' show FeesLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/setup.dart';

class _Connections extends Mock implements WalletConnectionPort {}

class _Mempool extends Mock implements Mempool {}

class _MempoolServers extends Mock implements MempoolServerSettings {}

void main() {
  for (final (direct, selected) in [(true, 'Mempool'), (false, 'Electrum')]) {
    testWidgets('settings select $selected without a saved source', (
      tester,
    ) async {
      const network = BitcoinNetwork.testnet;
      final mempool = _Mempool();
      final servers = _MempoolServers();
      when(() => mempool.servers).thenReturn(servers);
      when(() => servers.activeBase(network: network))
          .thenAnswer((_) async => Ok(Uri.https('mempool.example')));
      final fees = Fees.open(
        connections: _Connections(),
        mempool: mempool,
        readPreference: (_) async => null,
        writePreference: (_, _) async => fail('Do not save the default'),
        allowsDirectFees: (actual) async {
          expect(actual, network);
          return direct;
        },
      );
      final feature = FeesFeature.mount(
        fees: () => fees,
        readBitcoinNetwork: () async => const Ok(network),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => FeesNavigation.openSettings(context),
                child: const Text('Open settings'),
              ),
            ),
          ),
          ...feature.routes,
        ],
      );
      addTearDown(router.dispose);
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp.router(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              FeesLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            supportedLocales: BullUiLocalizations.supportedLocales,
            routerConfig: router,
          ),
        );
        await tester.tap(find.text('Open settings'));
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(selected))
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        final other = direct ? 'Electrum' : 'Mempool';
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(other))
              .flagsCollection
              .isSelected,
          Tristate.isFalse,
        );
      } finally {
        semantics.dispose();
      }
    });
  }
}
